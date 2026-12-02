"""Export the local hardware catalog for the model viewer without network access."""

import argparse
from contextlib import closing
import json
import math
import os
from pathlib import Path
import re
import sqlite3
import tempfile
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parent
DATABASE = ROOT / "hardware.sqlite3"
OUTPUT = ROOT / "model-index.json"
AXES = ("X", "Y", "Z")

CATEGORY_ALIASES = {
    "gpu": "video-card", "oem_gpu_option": "video-card",
    "psu": "power-supply", "memory_ddr4": "memory", "memory_ddr5": "memory",
    "ssd_nvme": "internal-hard-drive", "ssd_sata": "internal-hard-drive",
    "hdd": "internal-hard-drive", "cpu_cooler_air": "cpu-cooler",
    "cpu_cooler_liquid": "cpu-cooler", "case_fan": "case-fan",
    "accessory_mouse": "mouse", "optical_drive": "optical-drive",
    "network_adapter": "wired-network-card", "sound_card": "sound-card",
}

# Standards and typical envelopes are estimates even for a declared form factor.
BOARD_TEMPLATES = {
    "atx": ("ATX", 244, 305), "matx": ("Micro ATX", 244, 244),
    "microatx": ("Micro ATX", 244, 244), "miniitx": ("Mini ITX", 170, 170),
    "minidtx": ("Mini DTX", 170, 203), "eatx": ("E-ATX", 277, 305),
    "xlatx": ("XL-ATX", 264, 345), "ssiceb": ("SSI CEB", 267, 305),
    "ceb": ("SSI CEB", 267, 305), "ceblike": ("CEB-like", 277, 305),
    "eeb": ("SSI EEB", 330, 305), "eatxeeb": ("SSI EEB", 330, 305),
}
CPU_TEMPLATES = {
    "LGA1151": (37.5, 4.5, 37.5), "LGA1200": (37.5, 4.5, 37.5),
    "LGA1700": (45, 4.5, 37.5), "LGA1851": (45, 4.5, 37.5),
    "LGA2066": (52.5, 5, 45), "LGA2011": (52.5, 5, 45),
    "LGA4677": (77.5, 6, 56.5), "LGA4710": (66.5, 6, 59.7),
    "AM4": (40, 4.5, 40), "AM5": (40, 4.5, 40),
    "STR4": (75.4, 6, 58.5), "STRX4": (75.4, 6, 58.5),
    "SWRX8": (75.4, 6, 58.5), "STR5": (75.4, 6, 58.5),
}
PSU_TEMPLATES = {
    "ATX": (150, 86, 150), "SFX": (125, 63.5, 100), "SFX-L": (125, 63.5, 130),
    "TFX": (85, 65, 175), "Flex ATX": (81.5, 40.5, 150),
}
CASE_TEMPLATES = {
    "ATX Mid Tower": (215, 465, 445), "ATX Full Tower": (245, 565, 530),
    "ATX Mini Tower": (200, 395, 390), "MicroATX Mid Tower": (205, 440, 410),
    "MicroATX Mini Tower": (200, 385, 365), "Mini ITX Tower": (180, 305, 300),
    "Mini ITX Desktop": (245, 120, 285), "MicroATX Desktop": (330, 135, 360),
    "MicroATX Slim": (315, 99, 355), "ATX Desktop": (430, 155, 410),
    "HTPC": (360, 110, 310), "ATX Test Bench": (360, 115, 370),
    "Mini ITX Test Bench": (225, 100, 245),
}
FALLBACKS = {
    "thermal-paste": ("Syringe", (110, 17, 17)),
    "mouse": ("Mouse", (64, 39, 119)),
    "webcam": ("Webcam", (78, 34, 42)),
    "optical-drive": ("Optical drive", (170, 41.3, 146)),
}
SLOT_COUNTS = {"Single-slot": 1, "Dual-slot": 2, "Triple-slot": 3, "Quad-slot": 4}
RADIATORS = {120: (120, 1), 140: (140, 1), 240: (120, 2),
             280: (140, 2), 360: (120, 3), 420: (140, 3)}
CASE_VARIANTS = {
    "fit_details:lian-li-a3-matx-black": "MicroATX Mini Tower",
    "fit_details:fractal-fd-c-rid1n-11": "Mini ITX Desktop",
    "fit_details:fractal-fd-c-mod1n-02": "Mini ITX Tower",
    "fit_details:fractal-fd-c-ter1n-03": "Mini ITX Desktop",
}


def number(value, unit=""):
    if isinstance(value, str):
        match = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*" + re.escape(unit) + r"\s*", value, re.I)
        if not match:
            return None
        value = float(match[1])
    if type(value) not in (int, float) or not math.isfinite(value) or value <= 0:
        return None
    return int(value) if int(value) == value else value


def link(value):
    if not isinstance(value, str) or any(c.isspace() or ord(c) < 32 or ord(c) == 127 or c == "\\" for c in value):
        return None
    try:
        parsed = urlsplit(value)
        if parsed.scheme in ("https", "http") and parsed.hostname and parsed.username is None:
            return value
    except ValueError:
        pass
    return None


def gpu_template(row, p, a, features):
    name = row["model"]
    length = number(a.get("dimensions_mm", {}).get("length")) or 240
    slots = number(p.get("slots") or a.get("slots_occupied")) or SLOT_COUNTS.get(a.get("slot_description"))
    if slots:
        features["slot_count"] = slots
    fan_count = number(p.get("fan_count"))
    match = re.search(r"\b(single|dual|twin|triple|[1-4])[- ]fans?\b", name, re.I)
    if match and fan_count is None:
        word = match[1].lower()
        fan_count = {"single": 1, "dual": 2, "twin": 2, "triple": 3}.get(word, number(word))
    if fan_count is not None:
        features["fan_count"] = fan_count
    # AMD uses LP for low power on this model. Its board height is unverified.
    low_power = row["id"] == "oem_gpu_details:amd-rx9060xt-lp"
    low_profile = not low_power and bool(re.search(r"\blow[- ]profile\b|\bLP\b", name, re.I))
    if low_profile:
        features["low_profile"] = True
    if row["source_id"] == "gpu_specs" or a.get("dimensions_scope") == "intel_reference_card":
        variant = "Reference card"
    elif row["category"] == "oem_gpu_option":
        variant = "OEM option"
    elif low_power:
        variant = "Low power GPU"
    elif row["category"] == "gpu":
        variant = "GPU reference"
    elif low_profile:
        variant = "Low profile"
    elif fan_count:
        variant = f"{fan_count} fan" if fan_count == 1 else f"{fan_count} fans"
    else:
        variant = "Graphics card"
    if a.get("slot_description") in ("IGP", "MXM Module"):
        return a["slot_description"], (70, 60, 6)
    height = 69 if low_profile else (112 if length < 210 else 125 if length < 300 else 140)
    thickness = round(slots * 20.32, 1) if slots else (36 if length < 210 else 43 if length < 300 else 58)
    return variant, (length, height, thickness)


def power_template(row, p, features):
    name = row["model"]
    form = p.get("form_factor") or p.get("Type")
    sfx_l = re.search(r"\bSFX[- ]?L\b", name, re.I)
    corsair_sf_l = row["manufacturer"] == "Corsair" and re.search(r"\bSF(?:850|1000)L\b", name, re.I)
    if form == "SFX" and (sfx_l or corsair_sf_l):
        form = "SFX-L"
    if not form and "ATX 3.1" in p.get("interfaces", []):
        form = "ATX"
    if form:
        features["form_factor"] = form
    watts = number(p.get("watts") or p.get("continuous_power_w")) or number(p.get("Wattage"), "W")
    if watts:
        features["watts"] = watts
    if form == "Mini ITX":
        # This retail label also covers DC-DC power boards. Allow PicoPSU models to stay small.
        return form, (50, 30, 30) if "picopsu" in name.lower() else (125, 63.5, 100)
    if form in PSU_TEMPLATES and form != "ATX":
        return form, PSU_TEMPLATES[form]
    depth = 180 if watts and watts >= 1000 else 160 if watts and watts >= 750 else 140
    return form or "PSU", (150, 86, depth)


def storage_template(row, p, a, features):
    form = a.get("form_factor") or p.get("form_factor") or p.get("Form Factor")
    interface = p.get("Interface") or p.get("interface")
    if interface:
        features["interface"] = interface
    if form:
        features["form_factor"] = form
    raw_type = p.get("Type") or p.get("storage_type", "")
    category = row["category"]
    ssd = "ssd" in raw_type.lower() or category.startswith("ssd_")
    hdd = "RPM" in raw_type or raw_type in ("HDD", "Hybrid") or category == "hdd"
    m2 = re.fullmatch(r"M\.2[ -]?(\d{2})(\d{2,3})", form or "", re.I)
    if m2:
        width, length = map(int, m2.groups())
        bus = (interface or "").upper()
        variant = "M.2 SSD"
        if category == "ssd_nvme" or "NVME" in bus:
            variant = "M.2 NVMe"
        elif "SATA" in bus:
            variant = "M.2 SATA"
        elif "PCIE" in bus:
            variant = "M.2 PCIe"
        return variant, (length, 3, width)
    if category == "ssd_nvme":
        return "M.2 NVMe", (80, 3, 22)
    if form == "mSATA":
        return "mSATA", (51, 4, 30)
    if form == "PCIe":
        return "PCIe SSD", (168, 18, 100)
    if form == '3.5"' or (hdd and not form):
        return '3.5" HDD' if hdd else '3.5" Drive', (147, 26.1, 101.6)
    height = 15 if interface == "U.2" or (interface and interface.startswith("SAS")) else 9.5 if hdd else 7
    return ('2.5" HDD' if hdd else '2.5" SSD' if ssd else '2.5" Drive'), (100, height, 69.85)


def cooler_template(row, p, a, features):
    radiator = number(p.get("radiator_class_mm")) or number(p.get("Radiator Size"), "mm")
    components = p.get("component_dimensions_mm", {})
    radiator_only = components.get("radiator_only")
    if row["category"] == "cpu_cooler_liquid" and not radiator:
        match = re.search(r"\b(120|140|240|280|360|420)\b", row["model"])
        radiator = int(match[1]) if match else None
    if radiator or row["category"] == "cpu_cooler_liquid":
        width, positions = RADIATORS.get(radiator, (120, 2))
        if radiator:
            features["radiator_class_mm"] = radiator
        if radiator in RADIATORS:
            features["radiator_fan_positions"] = positions
        if a.get("dimensions_scope") == "radiator_without_fans":
            radiator_only = a.get("dimensions_mm")
        if radiator_only:
            thickness = radiator_only.get("thickness", radiator_only.get("height"))
            features["radiator_only_mm"] = [radiator_only["length"], thickness, radiator_only["width"]]
            mounted_thickness = thickness + 25
        else:
            mounted_thickness = 52
        if any(re.search(r"\btwo P12\b", item) for item in a.get("exterior", [])):
            features["fan_count"] = 2
        variant = f"{radiator} mm AIO" if radiator else "AIO"
        return variant, (width * positions + 30, mounted_thickness, width)
    if re.search(r"\blow[- ]profile\b|\bNH-L9\b|\bAXP90\b", row["model"], re.I):
        return "Low-profile air", (100, 55, 100)
    if re.search(r"\bdual[- ]tower\b", row["model"], re.I):
        return "Dual-tower air", (140, 160, 145)
    return "Air cooler", (125, 150, 100)


def accessory_template(category, p, a, features):
    if category in ("case-accessory", "fan-controller"):
        form = a.get("form_factor") or p.get("form_factor")
        if isinstance(form, list):
            form = form[-1]
        bay = {5.25: (146, 42, 105), 3.5: (102, 25, 85), 2.5: (70, 15, 80)}
        return p.get("type") or "Fan controller", bay.get(form, (88, 19, 42))
    if category == "external-hard-drive":
        return ("Desktop", (176, 42, 115)) if p.get("type") == "Desktop" else ("Portable", (112, 17, 80))
    if category == "headphones":
        style = p.get("type", "Circumaural")
        sizes = {"Circumaural": (185, 205, 92), "Supra-aural": (170, 185, 72),
                 "In Ear": (52, 24, 44), "Earbud": (54, 25, 45)}
        return style, sizes[style]
    if category == "keyboard":
        style = p.get("style") or "Keyboard"
        width = 305 if style == "Mini" else 360 if p.get("tenkeyless") else 440
        return style, (width, 22 if style == "Slim" else 35, 140)
    if category == "monitor":
        diagonal = number(p.get("screen_size")) or 24
        ratio = re.fullmatch(r"(\d+):(\d+)", p.get("aspect_ratio", ""))
        w, h = map(int, ratio.groups()) if ratio else (16, 9)
        mm_per_unit = diagonal * 25.4 / math.hypot(w, h)
        features["screen_inches"] = diagonal
        return f'{diagonal:g}" display', (round(w * mm_per_unit + 16), round(h * mm_per_unit + 110), 205)
    if category in ("wired-network-card", "wireless-network-card", "sound-card"):
        interface = p.get("interface", "PCIe")
        if interface.startswith("USB"):
            return "USB adapter", (22, 12, 58)
        if "Mini-PCIe" in interface or interface.startswith("M.2"):
            return "Internal module", (30, 6, 51)
        return "Expansion card", (123, 108, 20)
    if category == "speakers":
        channels = number(p.get("configuration"))
        return (f"{channels:g} speakers" if channels and channels != 1 else "Speaker"), (135, 215, 170)
    if category == "ups":
        capacity = number(p.get("capacity_va")) or 900
        return "UPS", (145, 220, 370) if capacity >= 1500 else (100, 165, 290)
    return FALLBACKS[category]


def template(category, row, p, a, features):
    if category == "video-card":
        return gpu_template(row, p, a, features)
    if category == "motherboard":
        form = a.get("form_factor") or p.get("form_factor") or p.get("Form Factor") or ""
        code = re.sub(r"[^a-z]", "", form.lower())
        variant, width, height = BOARD_TEMPLATES.get(code, (form or "Motherboard", 244, 305))
        if form:
            features["form_factor"] = variant
        slots = number(p.get("memory_slots") or p.get("Memory Slots"))
        if slots:
            features["memory_slots"] = slots
        return variant, (width, 32, height)
    if category == "cpu":
        return row["socket"] or "Desktop CPU", CPU_TEMPLATES.get(row["socket"], (40, 4.5, 40))
    if category == "memory":
        memory = re.search(r"\bDDR[345]\b", str(p.get("memory_type") or p.get("Speed") or row["category"].replace("_", " ")), re.I)
        so_dimm = bool(re.search(r"\bSO[- ]?DIMM\b", row["model"], re.I))
        form = "SO-DIMM" if so_dimm else "DIMM"
        features["form_factor"] = form
        count = number(p.get("module_count"))
        modules = re.fullmatch(r"(\d+)\s*[x×]\s*\d+\s*GB", p.get("Modules", ""), re.I)
        if count or modules:
            features["module_count"] = count or int(modules[1])
        width = 67.6 if memory and memory[0].upper() == "DDR3" else 69.6
        variant = f"{memory[0].upper()} {form}" if memory else form
        return variant, (width, 30, 4) if so_dimm else (133.35, 34, 7)
    if category == "internal-hard-drive":
        return storage_template(row, p, a, features)
    if category == "power-supply":
        return power_template(row, p, features)
    if category == "cpu-cooler":
        return cooler_template(row, p, a, features)
    if category == "case":
        variant = p.get("Type") or CASE_VARIANTS.get(row["id"], "Chassis")
        rack = re.fullmatch(r"Rackmount (\d)U", variant)
        size = (437, int(rack[1]) * 44.45 - 1, 455) if rack else CASE_TEMPLATES.get(variant, CASE_TEMPLATES["ATX Mid Tower"])
        volume = number(p.get("External Volume"), "L")
        if volume and not rack:
            scale = min(1.6, max(0.65, (volume * 1_000_000 / math.prod(size)) ** (1 / 3)))
            size = tuple(round(axis * scale) for axis in size)
        return variant, size
    if category == "case-fan":
        fan_size = number(p.get("size")) or number(a.get("dimensions_mm", {}).get("width")) or 120
        features["fan_size_mm"] = fan_size
        thickness = 15 if re.search(r"\bslim\b", row["model"], re.I) else 25 if fan_size >= 80 else 15
        return f"{fan_size:g} mm fan", (fan_size, fan_size, thickness)
    return accessory_template(category, p, a, features)


def direct_axes(category, row, p, a, features):
    dims = a.get("dimensions_mm", {})
    scope = a.get("dimensions_scope") or a.get("geometry_scope")
    keys = ("width", "height", "depth")
    if category == "video-card":
        keys = ("length", "height", "thickness")
        if a.get("dimensions_with_bracket_mm"):
            features["card_body_mm"] = [dims.get(key) for key in keys]
            dims = a["dimensions_with_bracket_mm"]
            scope = "card_with_bracket"
        elif row["source_id"] == "gpu_specs":
            # The snapshot reports 15–61 mm alongside single-, dual- and triple-slot cards.
            keys = ("length", "height", "reported_width")
        elif scope == "intel_reference_card":
            # Intel reports the width of the card face (3.9 inches on the B70).
            keys = ("length", "reported_width", "thickness")
        elif dims and not scope:
            scope = "reported_length" if row["source_id"] == "retail" else "vendor_card_size"
    elif category == "motherboard":
        if "vendor_axis_1" in dims and row["source_id"] in {"manufacturer_supplement", "workstation_details"}:
            # These curated ATX/CEB/EEB sources list board height then width.
            keys = ("vendor_axis_2", "component_thickness", "vendor_axis_1")
        else:
            keys = ("width", "component_thickness", "height")
        if dims and not scope:
            scope = "motherboard_pcb"
    elif category == "memory":
        keys = ("length", "height", "thickness")
    elif category in {"internal-hard-drive", "optical-drive"}:
        keys = ("length" if "length" in dims else "depth",
                "thickness" if "thickness" in dims else "height", "width")
    elif category in {"case", "power-supply"}:
        keys = ("width", "height", "length" if "length" in dims else "depth")
    elif category == "case-fan":
        keys = ("width", "height", "thickness")
    elif row["category"] == "cpu_cooler_liquid":
        mounted = p.get("component_dimensions_mm", {}).get("radiator_with_fans")
        keys = ("length", "thickness", "width")
        if mounted:
            dims = mounted
            scope = "radiator_with_fans"
        elif scope == "radiator_without_fans":
            # Adding stock fans preserves the radiator length and width, but changes thickness.
            dims = {"length": dims["length"], "width": dims["width"]}
            scope = "radiator_with_estimated_fans"
    if scope:
        features["dimensions_scope"] = scope
    return tuple(number(dims.get(key)) for key in keys)


def make_entry(row):
    category = CATEGORY_ALIASES.get(row["category"], row["category"])
    p, a = json.loads(row["parameters"]), json.loads(row["appearance"])
    features = {}
    for key in ("mpn", "fan_count", "fan_mm"):
        if key in p:
            features[key] = p[key]
    if row["socket"]:
        features["socket"] = row["socket"]
    if row["gpu_family"]:
        features["gpu_family"] = row["gpu_family"]
    if a.get("color"):
        features["color"] = a["color"]
    if a.get("side_panel"):
        features["side_panel"] = a["side_panel"]
    detail = p.get("Chipset") if category == "video-card" else p.get("Capacity")
    if detail and category == "video-card" and p.get("Memory"):
        detail = f'{detail} · {p["Memory"]}'
    if isinstance(detail, str):
        features["product_detail"] = detail
    variant, estimate = template(category, row, p, a, features)
    measured = direct_axes(category, row, p, a, features)
    return {
        "id": row["id"], "category": category, "name": row["model"],
        "vendor": row["manufacturer"], "source": row["source_id"],
        "url": link(row["product_url"]),
        "image": link(a.get("preview_url")) or link(a.get("official_image_url")),
        "size_mm": [value if value is not None else default for value, default in zip(measured, estimate)],
        "estimated": [axis for axis, value in zip(AXES, measured) if value is None],
        "variant": variant, "features": features,
    }


def export(database, output):
    for protected in (database, DATABASE):
        if output.resolve() == protected.resolve() or (output.exists() and protected.exists() and output.samefile(protected)):
            raise ValueError(f"Output would replace a catalog database: {output}")
    encoder = json.JSONEncoder(ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    pending = None
    counts = {}
    ids = set()
    try:
        with closing(sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)) as db:
            db.row_factory = sqlite3.Row
            db.execute("BEGIN")
            with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n",
                                             dir=output.parent, prefix=f".{output.name}.",
                                             suffix=".tmp", delete=False) as stream:
                pending = Path(stream.name)
                stream.write('{"version":1,"entries":[\n')
                for table in ("parts", "reference_specs"):
                    counts[table] = 0
                    rows = db.execute(f"SELECT * FROM {table} ORDER BY id")
                    for row in rows:
                        entry = make_entry(row)
                        if entry["id"] in ids:
                            raise ValueError(f'Duplicate source ID: {entry["id"]}')
                        if ids:
                            stream.write(",\n")
                        stream.write(encoder.encode(entry))
                        ids.add(entry["id"])
                        counts[table] += 1
                stream.write("\n]}\n")
                stream.flush()
                os.fsync(stream.fileno())
        pending.replace(output)
    finally:
        if pending is not None:
            pending.unlink(missing_ok=True)
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", type=Path, default=DATABASE, help="input SQLite database (opened read-only)")
    parser.add_argument("--output", type=Path, default=OUTPUT, help="output JSON path (atomically replaced)")
    args = parser.parse_args()
    counts = export(args.database, args.output)
    print(f'{counts["parts"]:,} parts + {counts["reference_specs"]:,} reference specs -> {args.output}')


if __name__ == "__main__":
    main()
