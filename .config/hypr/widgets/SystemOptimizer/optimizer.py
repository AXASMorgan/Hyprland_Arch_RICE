#!/usr/bin/env python3
"""Arch Linux sistem bakım ve RAM yönetimi."""

from __future__ import annotations

import json
import os
import re
import shlex
import signal
import subprocess
import sys
from pathlib import Path
from typing import Any

CACHE_DIR = Path("/var/cache/pacman/pkg")
PACCACHE = "/usr/bin/paccache"
PACMAN = "/usr/bin/pacman"
SYSTEMCTL = "/usr/bin/systemctl"

GIB = 1024 ** 3
MIB = 1024 ** 2
MIN_PROCESS_MEMORY = 80 * MIB

# Tüm alt komutlar için İngilizce + nokta ondalık zorunlu (tr_TR virgül kullanır).
_SAFE_ENV = {**os.environ, "LC_ALL": "C", "LANG": "C"}

PROTECTED_PROCESSES = {
    "kate", "kitty", "zen-bin", "crealityprint",
    "isolated web co", "webextensions", "privileged cont",
    "webkitwebprocess", "webkitwebproces",
    "webkitnetworkprocess", "webkitnetworkpr",
    "hyprland", "quickshell", "noctalia", "waybar",
    "swaybg", "swayidle", "swaylock", "xwayland", "xorg",
    "hyprpolkitagent",
    "pipewire", "pipewire-pulse", "wireplumber",
    "systemd", "systemd-logind", "systemd-resolved",
    "dbus-daemon", "dbus-broker", "polkitd",
    "kwalletd", "gnome-keyring-daemon", "kded",
    "plasmashell", "kwin_wayland", "login", "agetty",
    "bash", "zsh", "fish", "sh", "sudo", "pkexec",
    "pacman", "python", "python3",
}

PROTECTED_PREFIXES = (
    "systemd", "dbus", "pipewire", "wireplumber",
    "xdg-desktop-portal", "hyprland", "quickshell",
)


def is_whitelisted(name: str, cmdline: str) -> bool:
    """Whitelist uygulamalarını ve yardımcı süreçlerini korur."""
    lower_name = name.lower()
    lower_cmdline = cmdline.lower()

    if lower_name in PROTECTED_PROCESSES:
        return True
    if any(lower_name.startswith(p) for p in PROTECTED_PREFIXES):
        return True
    if "/opt/zen-browser-bin/" in lower_cmdline or "zen-bin" in lower_cmdline:
        return True
    if "crealityprint" in lower_name or "crealityprint" in lower_cmdline:
        return True
    # Sıkı kitty eşleşmesi: "/kitty" tek başına veya argüman başında
    if re.search(r"/kitty(?:\s|$)", lower_cmdline):
        return True
    return False


def run_command(
    command: list[str],
    timeout: int = 300,
) -> subprocess.CompletedProcess[str]:
    """Komutu güvenli locale ile çalıştırır, timeout ve ENOENT yakalar."""
    try:
        return subprocess.run(
            command,
            capture_output=True,
            text=True,
            check=False,
            timeout=timeout,
            env=_SAFE_ENV,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(
            command, 124, "",
            f"Komut zaman aşımına uğradı ({timeout}s): {' '.join(command)}",
        )
    except FileNotFoundError:
        return subprocess.CompletedProcess(
            command, 127, "", f"Komut bulunamadı: {command[0]}",
        )


def directory_size(path: Path) -> int:
    total = 0
    try:
        with os.scandir(path) as entries:
            for entry in entries:
                try:
                    if entry.is_file(follow_symlinks=False):
                        total += entry.stat(follow_symlinks=False).st_size
                except OSError:
                    continue
    except OSError:
        return 0
    return total


def format_size(size: int) -> str:
    if size >= GIB:
        return f"{size / GIB:.2f} GiB"
    if size >= MIB:
        return f"{size / MIB:.0f} MiB"
    if size >= 1024:
        return f"{size / 1024:.0f} KiB"
    return f"{size} B"


_SIZE_RE = re.compile(
    r"([\d]+(?:[.,]\d+)?)\s*(B|KiB|MiB|GiB|TiB)",
    re.IGNORECASE,
)
_MULT = {"b": 1, "kib": 1024, "mib": 1024 ** 2,
         "gib": 1024 ** 3, "tib": 1024 ** 4}


def _parse_size_line(line: str) -> int | None:
    m = _SIZE_RE.search(line)
    if not m:
        return None
    value = float(m.group(1).replace(",", "."))
    return int(value * _MULT[m.group(2).lower()])


def get_reclaimable_cache() -> tuple[int, str | None]:
    """paccache -d çıktısından kurtarılabilir alanı çıkarır."""
    result = run_command([PACCACHE, "-d", "-k2", "-v"])
    if result.returncode != 0:
        return 0, result.stderr.strip() or "paccache taraması başarısız."

    output = f"{result.stdout}\n{result.stderr}"
    keyword = re.compile(
        r"(?:space|freed|saved|prune|remov)",
        re.IGNORECASE,
    )

    # İlk olarak anahtar kelime içeren satırlarda boyut ara (gürültüyü azaltır).
    for line in output.splitlines():
        if not keyword.search(line):
            continue
        size = _parse_size_line(line)
        if size is not None:
            return size, None

    # Hiçbir şey bulunamadıysa "nothing to prune" mu diye kontrol et.
    if re.search(r"no candidate|nothing to (?:do|prune)|up to date",
                 output, re.IGNORECASE):
        return 0, None

    return 0, "Kurtarılabilir önbellek alanı okunamadı."


def get_orphans() -> tuple[list[str], str | None]:
    result = run_command([PACMAN, "-Qtdq"])
    if result.returncode not in (0, 1):
        return [], (result.stderr.strip() or "Yetim paket taraması başarısız.")
    return [ln.strip() for ln in result.stdout.splitlines() if ln.strip()], None


def get_failed_units() -> tuple[list[str], str | None]:
    result = run_command([
        SYSTEMCTL, "--failed", "--no-legend", "--plain", "--no-pager",
    ])
    if result.returncode != 0:
        return [], (result.stderr.strip() or "Servis taraması başarısız.")
    return [ln.strip() for ln in result.stdout.splitlines() if ln.strip()], None


def read_process_info(pid: int) -> dict[str, Any] | None:
    process_dir = Path("/proc") / str(pid)
    try:
        status = (process_dir / "status").read_text(
            encoding="utf-8", errors="replace")
        uid_match = re.search(r"^Uid:\s+(\d+)", status, re.MULTILINE)
        rss_match = re.search(r"^VmRSS:\s+(\d+)\s+kB", status, re.MULTILINE)
        if not uid_match or not rss_match:
            return None
        uid = int(uid_match.group(1))
        memory = int(rss_match.group(1)) * 1024
        if uid != os.getuid() or memory < MIN_PROCESS_MEMORY:
            return None

        cmdline = (process_dir / "cmdline").read_bytes().replace(
            b"\0", b" ").decode("utf-8", errors="replace").strip()
        if not cmdline:
            return None

        comm = (process_dir / "comm").read_text(
            encoding="utf-8", errors="replace").strip()
        name = comm or cmdline.split()[0]

        if is_whitelisted(name, cmdline):
            return None

        environment = (process_dir / "environ").read_bytes()
        if b"WAYLAND_DISPLAY=" not in environment and b"DISPLAY=" not in environment:
            return None

        stat = (process_dir / "stat").read_text(
            encoding="utf-8", errors="replace")
        close_paren = stat.rfind(")")
        if close_paren < 0:
            return None
        stat_fields = stat[close_paren + 2:].split()
        if len(stat_fields) <= 19:
            return None

        start_ticks = int(stat_fields[19])
        if start_ticks <= 0:
            return None

        return {
            "pid": pid,
            "name": name[:35],
            "memory_bytes": memory,
            "memory": format_size(memory),
            "start_ticks": start_ticks,
            "command": cmdline[:100],
        }
    except (OSError, ValueError):
        return None


def get_processes() -> list[dict[str, Any]]:
    processes: list[dict[str, Any]] = []
    try:
        with os.scandir("/proc") as entries:
            for entry in entries:
                if not entry.name.isdigit():
                    continue
                p = read_process_info(int(entry.name))
                if p:
                    processes.append(p)
    except OSError:
        return processes
    processes.sort(key=lambda it: it["memory_bytes"], reverse=True)
    return processes[:12]


def stop_process(pid: int, expected_start_ticks: int) -> dict[str, Any]:
    if pid <= 1 or expected_start_ticks <= 0:
        raise ValueError("Geçersiz süreç bilgisi.")
    process = read_process_info(pid)
    if not process:
        raise ValueError(
            "Süreç bulunamadı veya güvenlik nedeniyle kapatılamaz.")
    if process["start_ticks"] != expected_start_ticks:
        raise ValueError(
            "Süreç bilgisi değişti. Lütfen listeyi yeniden tarayın.")
    os.kill(pid, signal.SIGTERM)
    return {
        "success": True,
        "message": f"{process['name']} uygulamasına kapanma sinyali gönderildi.",
    }


def scan() -> dict[str, Any]:
    errors: list[str] = []
    total_cache = directory_size(CACHE_DIR)
    reclaimable, cache_error = get_reclaimable_cache()
    if cache_error:
        errors.append(cache_error)

    orphans, orphan_error = get_orphans()
    if orphan_error:
        errors.append(orphan_error)

    failed_units, service_error = get_failed_units()
    if service_error:
        errors.append(service_error)

    processes = get_processes()

    percent = 0
    if total_cache > 0:
        percent = round(min(100, (reclaimable / total_cache) * 100))

    checks = [
        {
            "id": "cache",
            "label": "Paket önbelleği",
            "value": format_size(reclaimable),
            "detail": (
                f"{format_size(total_cache)} toplam önbelleğin "
                f"{format_size(reclaimable)} kadarı temizlenebilir."
            ),
            "status": "warning" if reclaimable > 0 else "good",
        },
        {
            "id": "orphans",
            "label": "Yetim paketler",
            "value": str(len(orphans)),
            "detail": (
                "Optimizasyon sırasında kaldırılacak."
                if orphans else "Yetim paket bulunamadı."
            ),
            "status": "warning" if orphans else "good",
        },
        {
            "id": "services",
            "label": "Başarısız servisler",
            "value": str(len(failed_units)),
            "detail": (
                "Servisler manuel incelenmeli."
                if failed_units else "Başarısız servis bulunamadı."
            ),
            "status": "warning" if failed_units else "good",
        },
    ]

    return {
        "percent": percent,
        "percent_label": "Önbellek temizleme oranı",
        "reclaimable_bytes": reclaimable,
        "total_cache_bytes": total_cache,
        "checks": checks,
        "orphans": orphans,
        "failed": failed_units,
        "processes": processes,
        "scan_errors": errors,
    }


def _run_privileged(parts: list[list[str]], timeout: int = 600) -> subprocess.CompletedProcess[str]:
    """Birden çok komutu TEK pkexec çağrısında çalıştırır (tek parola)."""
    script = " && ".join(
        " ".join(shlex.quote(a) for a in cmd) for cmd in parts
    )
    try:
        return subprocess.run(
            ["pkexec", "/bin/sh", "-c", script],
            capture_output=True, text=True, check=False,
            timeout=timeout, env=_SAFE_ENV,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(
            [], 124, "", "Yetkili işlem zaman aşımına uğradı.")
    except FileNotFoundError:
        return subprocess.CompletedProcess(
            [], 127, "", "pkexec bulunamadı.")


def optimize() -> dict[str, Any]:
    if not Path(PACCACHE).exists():
        return {"success": False, "message": "paccache bulunamadı."}

    packages, error = get_orphans()
    if error:
        return {
            "success": False,
            "message": "Yetim paket temizliği başarısız: " + error,
            "scan": scan(),
        }

    if any(not re.fullmatch(r"[A-Za-z0-9@._+-]+", p) for p in packages):
        return {
            "success": False,
            "message": "Geçersiz paket adı tespit edildi.",
            "scan": scan(),
        }

    # Tek parola: iki işi tek pkexec çağrısında birleştir.
    parts: list[list[str]] = []
    if packages:
        parts.append([PACMAN, "-Rns", "--noconfirm", "--", *packages])
    parts.append([PACCACHE, "-r", "-k2"])

    result = _run_privileged(parts)
    if result.returncode != 0:
        detail = (
            (result.stderr or result.stdout or "")
            .strip().splitlines()
        )
        msg = detail[-1] if detail else f"kod {result.returncode}"
        return {
            "success": False,
            "message": "Temizlik başarısız: " + msg,
            "scan": scan(),
        }

    msgs = []
    if packages:
        msgs.append(f"{len(packages)} yetim paket kaldırıldı.")
    else:
        msgs.append("Yetim paket bulunamadı.")
    msgs.append("Eski paket önbelleği temizlendi.")
    return {
        "success": True,
        "message": " ".join(msgs),
        "scan": scan(),
    }


def main() -> None:
    try:
        if len(sys.argv) < 2:
            raise ValueError("Kullanım: optimizer.py scan|optimize|stop")

        operation = sys.argv[1]
        if operation == "scan":
            result = scan()
        elif operation == "optimize":
            result = optimize()
        elif operation == "stop":
            if len(sys.argv) != 4:
                raise ValueError(
                    "Kullanım: optimizer.py stop PID START_TICKS")
            result = stop_process(int(sys.argv[2]), int(sys.argv[3]))
        else:
            raise ValueError(f"Bilinmeyen işlem: {operation}")

        # İşlenmiş hatalar bile exit 0 + success:false ile döner.
        # Böylece QML JSON'u her zaman okuyabilir.
        print(json.dumps(result, ensure_ascii=False))
        sys.exit(0)

    except Exception as error:
        # İşlenemeyen hata: JSON'a yaz, QML'e success:false olarak ulaşsın.
        try:
            print(json.dumps({
                "success": False,
                "message": str(error),
                "scan_errors": [str(error)],
            }, ensure_ascii=False))
        except Exception:
            print(json.dumps({
                "success": False,
                "message": "Kritik hata; detay yazdırılamadı.",
            }, ensure_ascii=False))
        # exit 0: QML çıktıyı okusun, kullanıcı gerçek mesajı görsün.
        sys.exit(0)


if __name__ == "__main__":
    main()
