#!/usr/bin/env bash
# ==============================================================================
# switch-kde-theme.sh — Bascule Tokyo Day / Tokyo Night (KDE Plasma 6)
# ==============================================================================
# Usage :
#   tokyo-theme day               # Passe en thème clair (Tokyo Day)
#   tokyo-theme night             # Passe en thème sombre (Tokyo Night)
#   tokyo-theme toggle            # Inverse le thème actuel
#   tokyo-theme auto              # Applique day/night selon lever & coucher de soleil
#   tokyo-theme auto --on-transition  # Utilisé par le timer systemd (respecte les overrides manuels)
#   tokyo-theme status            # Affiche le thème actif et les horaires solaires du jour
# ==============================================================================

set -euo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
CONF_DIR="$(cd "$SCRIPT_DIR/../conf" 2>/dev/null && pwd || true)"

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/tokyo-theme.conf"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/tokyo-theme"
STATE_FILE="$STATE_DIR/state"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/tokyo-theme"

# Assurer l'accès au bus D-Bus de session (utile depuis un service systemd --user)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi

QDBUS_BIN="$(command -v qdbus6 || command -v qdbus-qt6 || true)"

QUIET=0
FORCE=0
ON_TRANSITION=0

log() {
    if [ "$QUIET" -eq 0 ]; then
        printf '%s\n' "$*"
    fi
}

# --- Lecture de la configuration utilisateur ----------------------------------
MODE="auto"
LATITUDE=""
LONGITUDE=""
SUNRISE=""
SUNSET=""
SUNRISE_OFFSET_MINUTES="0"
SUNSET_OFFSET_MINUTES="0"

load_config() {
    if [ -f "$CONFIG_FILE" ]; then
        local line key val
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%%#*}"
            line="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
            [ -z "$line" ] && continue
            [[ "$line" != *=* ]] && continue
            key="${line%%=*}"
            val="${line#*=}"
            key="$(printf '%s' "$key" | tr -d '[:space:]')"
            val="$(printf '%s' "$val" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//")"
            case "$key" in
                MODE) MODE="$val" ;;
                LATITUDE) LATITUDE="$val" ;;
                LONGITUDE) LONGITUDE="$val" ;;
                SUNRISE) SUNRISE="$val" ;;
                SUNSET) SUNSET="$val" ;;
                SUNRISE_OFFSET_MINUTES) SUNRISE_OFFSET_MINUTES="${val:-0}" ;;
                SUNSET_OFFSET_MINUTES) SUNSET_OFFSET_MINUTES="${val:-0}" ;;
            esac
        done < "$CONFIG_FILE"
    fi
}

# --- Lecture / écriture de l'état ---------------------------------------------
ACTIVE_THEME=""
LAST_AUTO_PERIOD=""

load_state() {
    if [ -f "$STATE_FILE" ]; then
        local line key val
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in
                ACTIVE_THEME=*) ACTIVE_THEME="${line#ACTIVE_THEME=}" ;;
                LAST_AUTO_PERIOD=*) LAST_AUTO_PERIOD="${line#LAST_AUTO_PERIOD=}" ;;
            esac
        done < "$STATE_FILE"
    fi
}

save_state() {
    local active="$1"
    local last_auto="$2"
    mkdir -p "$STATE_DIR"
    cat > "$STATE_FILE" <<EOF
ACTIVE_THEME=$active
LAST_AUTO_PERIOD=$last_auto
EOF
}

detect_current_theme() {
    local scheme=""
    if command -v kreadconfig6 >/dev/null 2>&1; then
        scheme="$(kreadconfig6 --file kdeglobals --group General --key ColorScheme 2>/dev/null || true)"
    elif [ -f "$HOME/.config/kdeglobals" ]; then
        scheme="$(awk -F= '/^ColorScheme=/{print $2; exit}' "$HOME/.config/kdeglobals" 2>/dev/null || true)"
    fi

    case "$scheme" in
        TokyoDay) echo "day" ;;
        TokyoNight) echo "night" ;;
        *)
            load_state
            if [ -n "$ACTIVE_THEME" ]; then
                echo "$ACTIVE_THEME"
            else
                echo "night"
            fi
            ;;
    esac
}

# --- Résolution des horaires solaires (lever / coucher de soleil) -------------
# Sortie (lignes KEY=VALUE) :
#   PERIOD=day|night
#   SUNRISE_HM=HH:MM
#   SUNSET_HM=HH:MM
#   SOURCE=...
#   NEXT_THEME=day|night
#   NEXT_TIME=...
resolve_solar_schedule() {
    python3 - \
        "$LATITUDE" "$LONGITUDE" "$SUNRISE" "$SUNSET" \
        "$SUNRISE_OFFSET_MINUTES" "$SUNSET_OFFSET_MINUTES" <<'PYEOF'
import configparser
import datetime as dt
import json
import math
import os
import re
import subprocess
import sys

cfg_lat, cfg_lon, cfg_sunrise, cfg_sunset, off_rise_s, off_set_s = sys.argv[1:7]

def parse_int(val, default=0):
    try:
        return int(val)
    except (ValueError, TypeError):
        return default

def parse_float(val):
    try:
        return float(val)
    except (ValueError, TypeError):
        return None

off_rise = parse_int(off_rise_s, 0)
off_set = parse_int(off_set_s, 0)

now = dt.datetime.now().astimezone()
today = now.date()
local_tz = now.tzinfo

def parse_hm(hm_str, target_date):
    parts = hm_str.strip().split(":")
    if len(parts) < 2:
        return None
    try:
        h, m = int(parts[0]), int(parts[1])
        s = int(parts[2]) if len(parts) >= 3 else 0
        return dt.datetime(target_date.year, target_date.month, target_date.day, h, m, s, tzinfo=local_tz)
    except ValueError:
        return None

def noaa_sunrise_sunset(target_date, lat, lon):
    """Calcul astronomique NOAA du lever et coucher de soleil (précision ~1 min)."""
    # Julian Day à 00:00 UTC
    y_d, m_d, d_d = target_date.year, target_date.month, target_date.day
    if m_d <= 2:
        y_d -= 1
        m_d += 12
    a = y_d // 100
    b = 2 - a + (a // 4)
    jd = int(365.25 * (y_d + 4716)) + int(30.6001 * (m_d + 1)) + d_d + b - 1524.5
    # Midi solaire approximatif pour améliorer la précision
    jd_noon = jd + 0.5 - (lon / 360.0)
    t = (jd_noon - 2451545.0) / 36525.0

    l0 = (280.46646 + t * (36000.76983 + 0.0003032 * t)) % 360.0
    m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
    e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)

    m_rad = math.radians(m)
    c = (
        math.sin(m_rad) * (1.914602 - t * (0.004817 + 0.000014 * t))
        + math.sin(2 * m_rad) * (0.019993 - 0.000101 * t)
        + math.sin(3 * m_rad) * 0.000289
    )
    sun_lon = l0 + c
    omega = 125.04 - 1934.136 * t
    app_lon = sun_lon - 0.00569 - 0.00478 * math.sin(math.radians(omega))

    eps0 = 23.0 + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0
    eps = eps0 + 0.00256 * math.cos(math.radians(omega))

    decl = math.asin(math.sin(math.radians(eps)) * math.sin(math.radians(app_lon)))
    y_eq = math.tan(math.radians(eps / 2.0)) ** 2
    l0_rad = math.radians(l0)
    eq_time = 4.0 * math.degrees(
        y_eq * math.sin(2 * l0_rad)
        - 2.0 * e * math.sin(m_rad)
        + 4.0 * e * y_eq * math.sin(m_rad) * math.cos(2 * l0_rad)
        - 0.5 * y_eq * y_eq * math.sin(4 * l0_rad)
        - 1.25 * e * e * math.sin(2 * m_rad)
    )

    lat_rad = math.radians(lat)
    cos_ha = (math.cos(math.radians(90.833)) / (math.cos(lat_rad) * math.cos(decl))) - (
        math.tan(lat_rad) * math.tan(decl)
    )

    base_utc = dt.datetime(target_date.year, target_date.month, target_date.day, tzinfo=dt.timezone.utc)
    if cos_ha < -1.0:
        # Soleil de minuit (jour polaire)
        return (
            dt.datetime(target_date.year, target_date.month, target_date.day, 0, 0, tzinfo=local_tz),
            dt.datetime(target_date.year, target_date.month, target_date.day, 23, 59, tzinfo=local_tz),
        )
    if cos_ha > 1.0:
        # Nuit polaire
        noon_local = dt.datetime(target_date.year, target_date.month, target_date.day, 12, 0, tzinfo=local_tz)
        return noon_local, noon_local

    ha_deg = math.degrees(math.acos(cos_ha))
    solar_noon_min = 720.0 - 4.0 * lon - eq_time
    sunrise_min = solar_noon_min - 4.0 * ha_deg
    sunset_min = solar_noon_min + 4.0 * ha_deg

    sunrise_dt = (base_utc + dt.timedelta(minutes=sunrise_min)).astimezone(local_tz)
    sunset_dt = (base_utc + dt.timedelta(minutes=sunset_min)).astimezone(local_tz)
    return sunrise_dt, sunset_dt

def is_knighttime_default_fallback(cycles):
    """Détecte le planning statique par défaut de knighttimed (06:00-06:30 / 18:00-18:30)
    renvoyé quand aucune localisation réelle ni horaire manuel n'est configuré dans KDE."""
    if not cycles:
        return False

    # Si l'utilisateur a explicitement choisi Source=Times dans knighttimerc,
    # des horaires fixes sont volontaires.
    cfg_dir = os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))
    kt_path = os.path.join(cfg_dir, "knighttimerc")
    if os.path.isfile(kt_path):
        cp = configparser.RawConfigParser(interpolation=None)
        try:
            cp.read(kt_path, encoding="utf-8")
            if cp.get("General", "Source", fallback="Location") == "Times":
                return False
        except Exception:
            pass

    # Un vrai calcul astronomique varie chaque jour (équation du temps ~20-30 s/jour).
    # Sans localisation, knighttimed renvoie exactement 12:00 / 06:00-06:30 / 18:00-18:30
    # sur tous les jours.
    signatures = set()
    valid_count = 0
    for cycle in cycles:
        if len(cycle) < 5:
            continue
        valid_count += 1
        times = tuple(
            dt.datetime.fromtimestamp(ms / 1000.0, tz=dt.timezone.utc)
            .astimezone(local_tz)
            .strftime("%H:%M:%S")
            for ms in cycle[:5]
        )
        signatures.add(times)

    if len(signatures) == 1:
        only = next(iter(signatures))
        if only == ("12:00:00", "06:00:00", "06:30:00", "18:00:00", "18:30:00"):
            return True
        if valid_count >= 3:
            return True
    return False

def query_knighttimed():
    """Interroge org.kde.NightTime.Manager (KDE Plasma 6.5+) pour le lever/coucher du jour."""
    try:
        res = subprocess.run(
            [
                "busctl", "--user", "--json=short", "call",
                "org.kde.NightTime", "/org/kde/NightTime/Manager",
                "org.kde.NightTime.Manager", "Subscribe", "a{sv}", "0",
            ],
            capture_output=True, text=True, timeout=2, check=True,
        )
        payload = json.loads(res.stdout)
        entries = payload.get("data", [{}])[0]
        cookie = entries.get("Cookie", {}).get("data")
        if cookie is not None:
            subprocess.run(
                [
                    "busctl", "--user", "call",
                    "org.kde.NightTime", "/org/kde/NightTime/Manager",
                    "org.kde.NightTime.Manager", "Unsubscribe", "u", str(cookie),
                ],
                capture_output=True, timeout=2, check=False,
            )

        sched = entries.get("Schedule", {}).get("data", [])
        if len(sched) == 2 and sched[0] == "dynamic":
            cycles = sched[1].get("data", [])
            if is_knighttime_default_fallback(cycles):
                return None
            best = None
            best_diff = None
            for cycle in cycles:
                if len(cycle) < 5:
                    continue
                noon_ms, m_start, m_end, e_start, e_end = cycle[:5]
                noon_dt = dt.datetime.fromtimestamp(noon_ms / 1000.0, tz=dt.timezone.utc).astimezone(local_tz)
                diff = abs((noon_dt.date() - today).days)
                if best is None or diff < best_diff:
                    best = (m_start, m_end, e_start, e_end)
                    best_diff = diff
            if best is not None and best_diff == 0:
                m_start, m_end, e_start, e_end = best
                sunrise_ms = (m_start + m_end) / 2.0
                sunset_ms = (e_start + e_end) / 2.0
                sr = dt.datetime.fromtimestamp(sunrise_ms / 1000.0, tz=dt.timezone.utc).astimezone(local_tz)
                ss = dt.datetime.fromtimestamp(sunset_ms / 1000.0, tz=dt.timezone.utc).astimezone(local_tz)
                return sr, ss
    except Exception:
        return None
    return None

def read_kde_night_config():
    """Lit ~/.config/knighttimerc (Plasma 6.5+) ou ~/.config/kwinrc [NightColor]."""
    cfg_dir = os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))

    kt_path = os.path.join(cfg_dir, "knighttimerc")
    if os.path.isfile(kt_path):
        cp = configparser.RawConfigParser(interpolation=None)
        try:
            cp.read(kt_path, encoding="utf-8")
            src = cp.get("General", "Source", fallback="Location")
            if src == "Times":
                sr_s = cp.get("Times", "SunriseStart", fallback="")
                ss_s = cp.get("Times", "SunsetStart", fallback="")
                sr = parse_hm(sr_s, today)
                ss = parse_hm(ss_s, today)
                if sr and ss:
                    return ("times", sr, ss, "KDE knighttimerc (horaires manuels)")
            else:
                lat = parse_float(cp.get("Location", "Latitude", fallback=""))
                lon = parse_float(cp.get("Location", "Longitude", fallback=""))
                if lat is not None and lon is not None and (abs(lat) > 0.001 or abs(lon) > 0.001):
                    return ("coords", lat, lon, f"KDE knighttimerc ({lat:.4f}, {lon:.4f})")
        except Exception:
            pass

    kwin_path = os.path.join(cfg_dir, "kwinrc")
    if os.path.isfile(kwin_path):
        cp = configparser.RawConfigParser(interpolation=None)
        try:
            cp.read(kwin_path, encoding="utf-8")
            if cp.has_section("NightColor"):
                lat = parse_float(cp.get("NightColor", "LatitudeFixed", fallback=""))
                lon = parse_float(cp.get("NightColor", "LongitudeFixed", fallback=""))
                if lat is not None and lon is not None and (abs(lat) > 0.001 or abs(lon) > 0.001):
                    return ("coords", lat, lon, f"KDE kwinrc [NightColor] ({lat:.4f}, {lon:.4f})")
        except Exception:
            pass

    return None

def parse_iso6709_coords(coord_str):
    """Parse une coordonnée ISO 6709 de zone.tab (ex. +4852+00220 ou +404251-0740023)."""
    m = re.match(r"^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$", coord_str.strip())
    if not m:
        return None
    lat_sign, lat_d, lat_m, lat_s, lon_sign, lon_d, lon_m, lon_s = m.groups()
    lat = int(lat_d) + int(lat_m) / 60.0 + (int(lat_s) / 3600.0 if lat_s else 0.0)
    lon = int(lon_d) + int(lon_m) / 60.0 + (int(lon_s) / 3600.0 if lon_s else 0.0)
    if lat_sign == "-":
        lat = -lat
    if lon_sign == "-":
        lon = -lon
    return lat, lon

def lookup_zonetab_coords(tz_name):
    """Recherche les coordonnées d'un fuseau IANA dans /usr/share/zoneinfo/zone*.tab."""
    if not tz_name:
        return None
    for path in ("/usr/share/zoneinfo/zone.tab", "/usr/share/zoneinfo/zone1970.tab"):
        if not os.path.isfile(path):
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#"):
                        continue
                    parts = line.rstrip("\n").split("\t")
                    if len(parts) >= 3 and parts[2] == tz_name:
                        coords = parse_iso6709_coords(parts[1])
                        if coords is not None:
                            return coords
        except OSError:
            pass
    return None

def timezone_fallback_coords():
    """Déduit des coordonnées raisonnables à partir du fuseau horaire KDE ou système."""
    tz_map = {
        "Europe/Paris": (48.8566, 2.3522, "Europe/Paris"),
        "Europe/Brussels": (50.8503, 4.3517, "Europe/Brussels"),
        "Europe/Zurich": (47.3769, 8.5417, "Europe/Zurich"),
        "Europe/Luxembourg": (49.6116, 6.1319, "Europe/Luxembourg"),
        "Europe/London": (51.5074, -0.1278, "Europe/London"),
        "Europe/Berlin": (52.5200, 13.4050, "Europe/Berlin"),
        "Europe/Madrid": (40.4168, -3.7038, "Europe/Madrid"),
        "Europe/Rome": (41.9028, 12.4964, "Europe/Rome"),
        "Europe/Amsterdam": (52.3676, 4.9041, "Europe/Amsterdam"),
        "America/Toronto": (43.6532, -79.3832, "America/Toronto"),
        "America/Montreal": (45.5017, -73.5673, "America/Montreal"),
        "America/New_York": (40.7128, -74.0060, "America/New_York"),
        "America/Los_Angeles": (34.0522, -118.2437, "America/Los_Angeles"),
        "Asia/Tokyo": (35.6762, 139.6503, "Asia/Tokyo"),
    }
    tz_name = ""
    cfg_dir = os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))
    ktz_path = os.path.join(cfg_dir, "ktimezonedrc")
    if os.path.isfile(ktz_path):
        cp = configparser.RawConfigParser(interpolation=None)
        try:
            cp.read(ktz_path, encoding="utf-8")
            tz_name = cp.get("TimeZones", "LocalZone", fallback="").strip()
        except Exception:
            pass
    if not tz_name:
        try:
            link = os.path.realpath("/etc/localtime")
            if "zoneinfo/" in link:
                tz_name = link.split("zoneinfo/", 1)[1]
        except OSError:
            pass
    if tz_name in tz_map:
        lat, lon, label = tz_map[tz_name]
        return lat, lon, f"NOAA fuseau horaire ({label}: {lat:.4f}, {lon:.4f})"
    zt_coords = lookup_zonetab_coords(tz_name)
    if zt_coords is not None:
        lat, lon = zt_coords
        return lat, lon, f"NOAA fuseau horaire ({tz_name}: {lat:.4f}, {lon:.4f})"
    return 48.8566, 2.3522, "NOAA fallback (Paris par défaut : 48.8566, 2.3522)"

# Résolution par priorité
sunrise_dt = None
sunset_dt = None
source = ""
coords_used = None

# 1. Horaires fixes dans ~/.config/tokyo-theme.conf
if cfg_sunrise and cfg_sunset:
    sr = parse_hm(cfg_sunrise, today)
    ss = parse_hm(cfg_sunset, today)
    if sr and ss:
        sunrise_dt, sunset_dt = sr, ss
        source = "Config ~/.config/tokyo-theme.conf (horaires fixes)"

# 2. Coordonnées manuelles dans ~/.config/tokyo-theme.conf
if sunrise_dt is None and cfg_lat and cfg_lon:
    lat = parse_float(cfg_lat)
    lon = parse_float(cfg_lon)
    if lat is not None and lon is not None:
        coords_used = (lat, lon)
        sunrise_dt, sunset_dt = noaa_sunrise_sunset(today, lat, lon)
        source = f"Config ~/.config/tokyo-theme.conf (NOAA {lat:.4f}, {lon:.4f})"

# 3. Service natif KDE Plasma 6 NightTime (knighttimed)
if sunrise_dt is None:
    kt = query_knighttimed()
    if kt is not None:
        sunrise_dt, sunset_dt = kt
        source = "KDE NightTime (knighttimed)"

# 4. Fichiers de config KDE (knighttimerc / kwinrc)
if sunrise_dt is None:
    kde_cfg = read_kde_night_config()
    if kde_cfg is not None:
        kind, a, b, src_label = kde_cfg
        if kind == "times":
            sunrise_dt, sunset_dt = a, b
            source = src_label
        else:
            coords_used = (a, b)
            sunrise_dt, sunset_dt = noaa_sunrise_sunset(today, a, b)
            source = src_label

# 5. Fallback par fuseau horaire (NOAA)
if sunrise_dt is None:
    lat, lon, src_label = timezone_fallback_coords()
    coords_used = (lat, lon)
    sunrise_dt, sunset_dt = noaa_sunrise_sunset(today, lat, lon)
    source = src_label

# Appliquer les éventuels décalages (minutes)
sunrise_dt = sunrise_dt + dt.timedelta(minutes=off_rise)
sunset_dt = sunset_dt + dt.timedelta(minutes=off_set)

if sunrise_dt <= now < sunset_dt:
    period = "day"
    next_theme = "night"
    next_time = sunset_dt.strftime("aujourd'hui à %H:%M")
else:
    period = "night"
    next_theme = "day"
    if now < sunrise_dt:
        next_time = sunrise_dt.strftime("aujourd'hui à %H:%M")
    else:
        tomorrow = today + dt.timedelta(days=1)
        if coords_used is not None:
            tmr_sr, _ = noaa_sunrise_sunset(tomorrow, coords_used[0], coords_used[1])
            tmr_sr = tmr_sr + dt.timedelta(minutes=off_rise)
            next_time = tmr_sr.strftime("demain à %H:%M")
        else:
            next_time = sunrise_dt.strftime("demain vers %H:%M")

print(f"PERIOD={period}")
print(f"SUNRISE_HM={sunrise_dt.strftime('%H:%M')}")
print(f"SUNSET_HM={sunset_dt.strftime('%H:%M')}")
print(f"SOURCE={source}")
print(f"NEXT_THEME={next_theme}")
print(f"NEXT_TIME={next_time}")
PYEOF
}

# --- Application des composants du thème --------------------------------------

find_html_clock_layout() {
    local variant="$1" # day | night
    local filename="html-clock-layout.html"
    if [ "$variant" = "day" ]; then
        filename="html-clock-layout-day.html"
    fi

    local candidates=(
        "$DATA_DIR/$filename"
        "$CONF_DIR/plasma/$filename"
    )
    local p
    for p in "${candidates[@]}"; do
        if [ -n "$p" ] && [ -f "$p" ]; then
            echo "$p"
            return 0
        fi
    done
    return 1
}

find_tmux_theme() {
    local variant="$1" # day | night
    local filename="tokyonight.conf"
    if [ "$variant" = "day" ]; then
        filename="tokyoday.conf"
    fi

    local candidates=(
        "$HOME/.config/tmux/$filename"
        "$CONF_DIR/.config/tmux/$filename"
    )
    local p
    for p in "${candidates[@]}"; do
        if [ -n "$p" ] && [ -f "$p" ]; then
            echo "$p"
            return 0
        fi
    done
    return 1
}

apply_konsole_theme() {
    local variant="$1" # day | night
    local profile_name="TokyoNight"
    local profile_file="TokyoNight.profile"
    if [ "$variant" = "day" ]; then
        profile_name="TokyoDay"
        profile_file="TokyoDay.profile"
    fi

    local konsole_dir="$HOME/.local/share/konsole"
    [ -f "$konsole_dir/$profile_file" ] || return 0

    # 1. Profil par défaut pour les nouvelles fenêtres / onglets Konsole
    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file konsolerc --group "Desktop Entry" --key DefaultProfile "$profile_file" 2>/dev/null || true
    fi

    # 2. Bascule à chaud sur toutes les sessions Konsole ouvertes via D-Bus
    if [ -n "$QDBUS_BIN" ]; then
        local svc session
        while IFS= read -r svc; do
            svc="${svc// /}"
            [ -z "$svc" ] && continue
            while IFS= read -r session; do
                [ -z "$session" ] && continue
                "$QDBUS_BIN" "$svc" "$session" org.kde.konsole.Session.setProfile "$profile_name" >/dev/null 2>&1 || true
            done < <("$QDBUS_BIN" "$svc" 2>/dev/null | grep -E '^/Sessions/[0-9]+$' || true)
        done < <("$QDBUS_BIN" 2>/dev/null | grep -E '^[[:space:]]*org\.kde\.konsole' || true)
    fi
}

apply_html_clock_theme() {
    local variant="$1"
    [ -n "$QDBUS_BIN" ] || return 0
    command -v python3 >/dev/null 2>&1 || return 0

    local layout_file
    layout_file="$(find_html_clock_layout "$variant" || true)"
    [ -n "$layout_file" ] && [ -f "$layout_file" ] || return 0

    local plasma_js
    plasma_js="$(python3 - "$layout_file" <<'PYEOF'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    layout = f.read().rstrip("\n")
layout_js = json.dumps(layout, ensure_ascii=False)
print(f"""
function configureWidgets(containers) {{
    for (var i = 0; i < containers.length; i++) {{
        var widgets = containers[i].widgets();
        for (var j = 0; j < widgets.length; j++) {{
            var w = widgets[j];
            if (w.type === "com.marcinorlowski.htmlclock") {{
                w.currentConfigGroup = ["Appearance"];
                w.writeConfig("useUserLayout", true);
                w.writeConfig("useCustomFont", true);
                w.writeConfig("customFont", "JetBrains Mono NL,14,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0");
                w.currentConfigGroup = ["Layout"];
                w.writeConfig("layout", {layout_js});
                w.currentConfigGroup = ["Locale"];
                w.writeConfig("useSpecificLocaleEnabled", true);
                w.writeConfig("useSpecificLocaleLocaleName", "fr_FR");
                w.reloadConfig();
            }}
        }}
    }}
}}
configureWidgets(panels());
configureWidgets(desktops());
""")
PYEOF
)"
    "$QDBUS_BIN" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$plasma_js" >/dev/null 2>&1 || true
}

apply_tmux_theme() {
    local variant="$1"
    local src
    src="$(find_tmux_theme "$variant" || true)"
    [ -n "$src" ] && [ -f "$src" ] || return 0

    mkdir -p "$HOME/.config/tmux"
    ln -sfn "$src" "$HOME/.config/tmux/theme.conf"

    if command -v tmux >/dev/null 2>&1 && tmux list-sessions >/dev/null 2>&1; then
        tmux source-file "$HOME/.config/tmux/theme.conf" >/dev/null 2>&1 || true
    fi
}

is_plasma_session_ready() {
    if [ -n "$QDBUS_BIN" ]; then
        "$QDBUS_BIN" org.kde.plasmashell /PlasmaShell >/dev/null 2>&1 && return 0
        return 1
    fi
    if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]; then
        return 0
    fi
    if [ -n "${DISPLAY:-}" ]; then
        return 0
    fi
    return 1
}

apply_theme() {
    local target="$1" # day | night
    local scheme icon_theme icon_fallback label

    if [ "$target" = "day" ]; then
        scheme="TokyoDay"
        icon_theme="Papirus-Light"
        icon_fallback="Papirus"
        label="Tokyo Day (clair)"
    else
        scheme="TokyoNight"
        icon_theme="Papirus-Dark"
        icon_fallback="Papirus"
        label="Tokyo Night (sombre)"
    fi

    if is_plasma_session_ready; then
        # 1. Schéma de couleurs KDE Plasma 6 (+ mise à jour auto GTK / portail XDG / Plasma adaptatif)
        if command -v plasma-apply-colorscheme >/dev/null 2>&1; then
            plasma-apply-colorscheme "$scheme" >/dev/null 2>&1 || true
        fi

        # S'assurer que le thème Plasma est bien "default" (adaptatif aux couleurs)
        if command -v plasma-apply-desktoptheme >/dev/null 2>&1; then
            local current_dt=""
            if command -v kreadconfig6 >/dev/null 2>&1; then
                current_dt="$(kreadconfig6 --file plasmarc --group Theme --key name 2>/dev/null || true)"
            fi
            if [ "$current_dt" != "default" ]; then
                plasma-apply-desktoptheme default >/dev/null 2>&1 || true
            fi
        fi

        # 2. Icônes Papirus-Light / Papirus-Dark
        if [ -x /usr/libexec/plasma-changeicons ]; then
            if [ -d "/usr/share/icons/$icon_theme" ] || [ -d "$HOME/.local/share/icons/$icon_theme" ]; then
                /usr/libexec/plasma-changeicons "$icon_theme" >/dev/null 2>&1 || true
            elif [ -d "/usr/share/icons/$icon_fallback" ] || [ -d "$HOME/.local/share/icons/$icon_fallback" ]; then
                /usr/libexec/plasma-changeicons "$icon_fallback" >/dev/null 2>&1 || true
            fi
        fi

        # 3. Widget HTML Clock
        apply_html_clock_theme "$target"
    else
        log "[i] Session graphique KDE non détectée : seules les configs Konsole/tmux sont mises à jour."
    fi

    # 4. Konsole (profil par défaut + sessions déjà ouvertes)
    apply_konsole_theme "$target"

    # 5. tmux (fichier dynamique + rechargement à chaud)
    apply_tmux_theme "$target"

    log "[✓] Thème appliqué : $label"
}

# --- Commandes CLI ------------------------------------------------------------
usage() {
    cat <<EOF
Usage : $(basename "$0") <commande> [options]

Commandes :
  day       Applique immédiatement le thème clair Tokyo Day
  night     Applique immédiatement le thème sombre Tokyo Night
  toggle    Bascule entre Tokyo Day et Tokyo Night
  auto      Applique Tokyo Day ou Tokyo Night selon le lever / coucher de soleil
  status    Affiche le thème actif, la source solaire et les horaires du jour

Options :
  --on-transition  (avec auto) Ne bascule que lors d'un vrai changement de période
                   (préserve les choix manuels jusqu'au prochain lever/coucher)
  --force          (avec auto) Réapplique même si le thème est déjà actif
  -q, --quiet      Réduit la sortie console
  -h, --help       Affiche cette aide

Configuration : $CONFIG_FILE
EOF
}

CMD="${1:-status}"
if [ $# -gt 0 ]; then
    shift
fi

while [ $# -gt 0 ]; do
    case "$1" in
        --on-transition) ON_TRANSITION=1 ;;
        --force) FORCE=1 ;;
        -q|--quiet) QUIET=1 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "[X] Option inconnue : $1" >&2
            usage >&2
            exit 1
            ;;
    esac
    shift
done

load_config
load_state

case "$CMD" in
    -h|--help|help)
        usage
        exit 0
        ;;
    day|light)
        apply_theme "day"
        save_state "day" "${LAST_AUTO_PERIOD:-}"
        ;;
    night|dark)
        apply_theme "night"
        save_state "night" "${LAST_AUTO_PERIOD:-}"
        ;;
    toggle)
        current="$(detect_current_theme)"
        if [ "$current" = "day" ]; then
            apply_theme "night"
            save_state "night" "${LAST_AUTO_PERIOD:-}"
        else
            apply_theme "day"
            save_state "day" "${LAST_AUTO_PERIOD:-}"
        fi
        ;;
    auto)
        if [ "$ON_TRANSITION" -eq 1 ] && [ "$MODE" = "manual" ]; then
            exit 0
        fi

        PERIOD="" SUNRISE_HM="" SUNSET_HM="" SOURCE="" NEXT_THEME="" NEXT_TIME=""
        while IFS='=' read -r k v; do
            case "$k" in
                PERIOD) PERIOD="$v" ;;
                SUNRISE_HM) SUNRISE_HM="$v" ;;
                SUNSET_HM) SUNSET_HM="$v" ;;
                SOURCE) SOURCE="$v" ;;
                NEXT_THEME) NEXT_THEME="$v" ;;
                NEXT_TIME) NEXT_TIME="$v" ;;
            esac
        done < <(resolve_solar_schedule)

        if [ "$PERIOD" != "day" ] && [ "$PERIOD" != "night" ]; then
            echo "[X] Impossible de déterminer la période jour/nuit." >&2
            exit 1
        fi

        if [ "$ON_TRANSITION" -eq 1 ]; then
            if [ -n "$LAST_AUTO_PERIOD" ] && [ "$LAST_AUTO_PERIOD" = "$PERIOD" ]; then
                exit 0
            fi
            # Ne pas consommer la transition tant que la session graphique KDE n'est pas prête
            if ! is_plasma_session_ready; then
                exit 0
            fi
            apply_theme "$PERIOD"
            save_state "$PERIOD" "$PERIOD"
            exit 0
        fi

        current="$(detect_current_theme)"
        if [ "$FORCE" -eq 0 ] && [ "$current" = "$PERIOD" ] && [ "$LAST_AUTO_PERIOD" = "$PERIOD" ]; then
            log "[i] Déjà synchronisé : Tokyo $( [ "$PERIOD" = "day" ] && echo "Day" || echo "Night" ) (lever $SUNRISE_HM / coucher $SUNSET_HM)."
            exit 0
        fi

        apply_theme "$PERIOD"
        save_state "$PERIOD" "$PERIOD"
        ;;
    status)
        current="$(detect_current_theme)"
        PERIOD="" SUNRISE_HM="" SUNSET_HM="" SOURCE="" NEXT_THEME="" NEXT_TIME=""
        while IFS='=' read -r k v; do
            case "$k" in
                PERIOD) PERIOD="$v" ;;
                SUNRISE_HM) SUNRISE_HM="$v" ;;
                SUNSET_HM) SUNSET_HM="$v" ;;
                SOURCE) SOURCE="$v" ;;
                NEXT_THEME) NEXT_THEME="$v" ;;
                NEXT_TIME) NEXT_TIME="$v" ;;
            esac
        done < <(resolve_solar_schedule)

        timer_state="inconnu"
        if command -v systemctl >/dev/null 2>&1; then
            timer_state="$(systemctl --user is-active tokyo-theme-auto.timer 2>/dev/null || true)"
            [ -z "$timer_state" ] && timer_state="inactif"
        fi

        active_label="Tokyo Night (sombre)"
        [ "$current" = "day" ] && active_label="Tokyo Day (clair)"
        next_label="Tokyo Night"
        [ "$NEXT_THEME" = "day" ] && next_label="Tokyo Day"

        echo "=== Tokyo Theme (KDE Plasma 6) ==="
        echo "  Thème actif      : $active_label"
        echo "  Mode config      : $MODE ($CONFIG_FILE)"
        echo "  Timer systemd    : $timer_state (tokyo-theme-auto.timer)"
        echo "  Source solaire   : $SOURCE"
        echo "  Lever du soleil  : $SUNRISE_HM"
        echo "  Coucher du soleil: $SUNSET_HM"
        echo "  Prochain switch  : $next_label ($NEXT_TIME)"
        ;;
    *)
        echo "[X] Commande inconnue : $CMD" >&2
        usage >&2
        exit 1
        ;;
esac
