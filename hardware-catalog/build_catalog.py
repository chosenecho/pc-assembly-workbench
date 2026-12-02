"""Build the research catalog without modifying the playable Godot catalog."""

import argparse
import concurrent.futures
import csv
import hashlib
import html
import json
import re
import shutil
import sqlite3
import subprocess
import tempfile
import unicodedata
import urllib.request
import zipfile
from collections import Counter
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent
INTEL_FILES = (
    "intel_core_processors_v1_8.csv", "Intel_Core_Ultra_Processors_v1_10.csv",
    "intel_xeon_processors_v1_8.csv", "intel_pentium_processors_v1_8.csv",
    "intel_celeron_processors_v1_8.csv", "Intel_Processors_v1_9.csv",
)
EXTRA_CATEGORIES = (
    "case-accessory", "case-fan", "external-hard-drive", "fan-controller",
    "headphones", "keyboard", "monitor", "mouse", "optical-drive", "sound-card",
    "speakers", "thermal-paste", "ups", "webcam", "wired-network-card", "wireless-network-card",
)
AMD_SOCKETS = {"AM4", "AM5", "STR4", "STRX4", "SWRX8", "STR5"}
INTEL_SOCKETS = {"LGA1151", "LGA1200", "LGA1700", "LGA1851", "LGA2066", "LGA4677", "LGA4710"}
GENERIC_SOCKETS = AMD_SOCKETS | INTEL_SOCKETS
CHIPSET = re.compile(
    r"(?<![A-Z0-9])(?:[HBQZ][12345678]\d{2}|W[45678]\d{2}|[XC][2345678]\d{2}E?|"
    r"[AB][34568]\d{2}E?|H810E?|B860|W880|TRX40|TRX50|WRX80|WRX90|X399|X299)(?![0-9])"
)
INTEL_CORES = {
    "Skylake": "LGA1151", "Kaby Lake": "LGA1151", "Coffee Lake": "LGA1151",
    "Comet Lake": "LGA1200", "Rocket Lake": "LGA1200", "Alder Lake": "LGA1700",
    "Raptor Lake": "LGA1700", "Raptor Lake Refresh": "LGA1700", "Coffee Lake Refresh": "LGA1151", "Arrow Lake": "LGA1851", "Skylake-X": "LGA2066",
    "Kaby Lake-X": "LGA2066", "Cascade Lake": "LGA2066",
}
INTEL_PLATFORM = {
    "intel.lga1151.100-200": ("H110 B150 Q150 H170 Q170 Z170 B250 H270 Q250 Q270 Z270 C232 C236", "LGA1151"),
    "intel.lga1151.300": ("H310 B360 B365 H370 Q370 Z370 Z390 C242 C246", "LGA1151"),
    "intel.lga1200.400-500": ("H410 B460 H470 Q470 Z490 W480 H510 B560 H570 Q570 Z590 W580 C252 C256", "LGA1200"),
    "intel.lga1700.600-700": ("H610 B660 H670 Q670 Z690 W680 B760 H770 Z790 C262 C266", "LGA1700"),
    "intel.lga1851.800": ("H810 B860 Q870 Z890 W880", "LGA1851"),
}
EMPTY = (None, "", "-", "—", "N/A", [])


def compact(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def cleaned(obj):
    return {k: v for k, v in obj.items() if v not in EMPTY}


def text(value):
    return unicodedata.normalize("NFKC", str(value or "").replace("™", "").replace("®", "")).strip()


def key_for(value):
    return re.sub(r"[^a-z0-9]+", "-", text(value).lower()).strip("-")


def socket_key(value):
    return re.sub(r"[^A-Z0-9]", "", text(value).upper()).removeprefix("FC")


def number(value, unit=None):
    match = re.fullmatch(r"(\d+(?:\.\d+)?)(?:\s*" + re.escape(unit) + r")?" if unit else r"(\d+(?:\.\d+)?)", text(value), re.I)
    if match:
        result = float(match.group(1))
        return int(result) if result.is_integer() else result
    return None


def canonical_gpu(value):
    value = text(value).replace("VEGA", "Vega")
    value = re.sub(r"^(?:AMD|Intel|NVIDIA)\s+", "", value, flags=re.I)
    value = re.sub(r"^(?:GeForce\s+|Radeon\s+(?=RX\s))", "", value, flags=re.I)
    return key_for(value)


def gpu_family(name):
    name = text(name).upper()
    if re.search(r"\b(?:MOBILE|LAPTOP|MAX-Q|MX[1-9]\d{2}|MOBILITY)\b", name):
        return None
    nvidia = re.search(r"\b(?:GTX|GT|RTX)\s*(10\d{2}|16\d{2}|[2345]0\d{2})(?![\dM])", name)
    if nvidia and ("GEFORCE" in name or name.startswith(("GTX", "GT ", "RTX 20", "RTX 30", "RTX 40", "RTX 50"))):
        return "nvidia.geforce." + nvidia.group(1)[:2]
    if re.search(r"\b(?:TITAN X \(PASCAL\)|TITAN XP|TITAN V|TITAN RTX)\b|TITAN X \(PASCAL\)", name):
        return "nvidia.titan"
    if re.search(r"\b(?:QUADRO (?:P\d{3,4}|GP100|GV100|RTX)|RTX (?:PRO|A\d{3,4}|\d{3,4} (?:ADA|SFF))|T(?:400|600|1000))\b", name):
        return "nvidia.workstation"
    if re.search(r"\bG(?:T|TX)\s*1010\b", name):
        return "nvidia.geforce.10"
    if re.search(r"\bRADEON (?:PRO|AI PRO)(?: (?:W[X]? ?\d{3,4}|R\d{4}|VII|VEGA)| DUO POLARIS)", name):
        return "amd.workstation"
    if re.search(r"\b(?:RADEON (?:RX )?VEGA (?:56|64)|RADEON VII|VEGA FRONTIER EDITION)\b", name):
        return "amd.vega"
    amd = re.search(r"\bRADEON (?:RX\s*)?([56]\d{2}|[56789]\d{3})(?![\dM])", name)
    if amd:
        return "amd.radeon." + amd.group(1)[0] + "0" * (len(amd.group(1)) - 1)
    if re.search(r"\bARC (?:PRO )?[AB]\d{2,3}(?![\dM])\b", name):
        return "intel.arc.pro" if "ARC PRO" in name else "intel.arc." + re.search(r"ARC ([AB])", name).group(1).lower()
    return None


def platform_for(socket, chipset=None, codename=None, model=""):
    if socket == "LGA1151":
        for platform, (chipsets, expected_socket) in INTEL_PLATFORM.items():
            if socket == expected_socket and chipset in chipsets.split():
                return platform
        if codename in ("Skylake", "Kaby Lake"):
            return "intel.lga1151.100-200"
        if codename in ("Coffee Lake", "Coffee Lake Refresh") or re.search(r"Core i[3579][ -]*[89]\d{3}|Xeon E-2[12]\d{2}", model, re.I):
            return "intel.lga1151.300"
        return None
    if socket == "LGA2066":
        if chipset == "X299" or "Core i" in model:
            return "intel.lga2066.x299"
        if chipset == "C422" or "Xeon W-" in model:
            return "intel.lga2066.c422"
        return None
    return {
        "LGA1200": "intel.lga1200.400-500", "LGA1700": "intel.lga1700.600-700",
        "LGA1851": "intel.lga1851.800", "LGA4677": "intel.lga4677.w790", "LGA4710": "intel.lga4710.w890",
        "AM4": "amd.am4", "AM5": "amd.am5", "STR4": "amd.str4.x399",
        "STRX4": "amd.strx4.trx40", "SWRX8": "amd.swrx8.wrx80", "STR5": "amd.str5.trx50-wrx90",
    }.get(socket)


def intel_detection(model, code, declared_socket="", segment=""):
    socket = socket_key(declared_socket)
    if segment and segment.lower() not in ("desktop", "workstation", "embedded"):
        return None
    if socket:
        return socket if socket in INTEL_SOCKETS else None
    if re.search(r"\bXeon (?:E3-\d+ v[56]|E-21\d{2}[A-Z]*|E-22\d{2}[A-Z]*)$", model, re.I):
        return "LGA1151"
    if re.search(r"\bXeon E-23\d{2}[A-Z]*$", model, re.I):
        return "LGA1200"
    if re.search(r"\bXeon E-24\d{2}[A-Z]*$", model, re.I):
        return "LGA1700"
    if re.search(r"\bXeon W-(?:21|22)\d{2}[A-Z]*$", model, re.I):
        return "LGA2066"
    if re.search(r"\bXeon W[3579]-[23][45]\d{2}[A-Z]*$", model, re.I):
        return "LGA4677"
    if re.search(r"\bCore i[3579][ -]*\d{4,5}(?:K|F|KF|KS|S|T|E|TE|X|XE)?$|\bG\d{4}(?:E|TE|T)?$", model, re.I):
        return INTEL_CORES.get(code)
    return None


def appearance(spec, image=None):
    return cleaned({
        "preview_url": image if isinstance(image, str) and image.startswith("https://") else None,
        "color": spec.get("Color", spec.get("color")),
        "form_factor": spec.get("Form Factor", spec.get("form_factor")),
        "side_panel": spec.get("Side Panel"),
        "dimensions_mm": cleaned({"length": number(spec.get("Length"), "mm")}) or None,
    })


def retail_rows(cache, official_amd_cpus, board_evidence):
    with (cache / "retail.jsonl").open(encoding="utf-8") as stream:
        for line in stream:
            if not line.strip():
                continue
            r = json.loads(line)
            category, model, spec = r["category"], r["name"], r["specs"]
            spec = cleaned({k: v for k, v in spec.items() if k != "Price / GB"})
            socket = platform = family = gpu_model = None
            scope = "accessory_date_unspecified"
            if category == "motherboard":
                socket = socket_key(spec.get("Socket / CPU"))
                if socket not in GENERIC_SOCKETS:
                    continue
                chip = CHIPSET.search(text(model).upper()) or CHIPSET.search((r.get("url") or "").split("/product/")[-1].upper())
                evidence = board_evidence.get(model.casefold()) if socket == "LGA1151" else None
                chipset = evidence["chipset"] if evidence else chip.group() if chip else None
                platform = platform_for(socket, chipset)
                scope = "socket_in_scope" if platform else "socket_group_unresolved"
                if evidence:
                    spec["manufacturer_chipset_evidence"] = evidence
                elif chipset:
                    spec["chipset_from_model_name"] = chipset
            elif category == "video-card":
                gpu_model = spec.get("Chipset")
                family = gpu_family(gpu_model)
                if not family:
                    continue
                scope = ("desktop_gpu_family_needs_board_evidence"
                         if canonical_gpu(gpu_model) in {"radeon-520", "radeon-530", "radeon-540", "radeon-610", "radeon-620", "radeon-625", "rx-6300", "rx-6500"}
                         else "desktop_gpu_family")
            elif category == "cpu":
                code = str(spec.get("Microarchitecture", "")).replace("Coffee Lake Refresh", "Coffee Lake").replace("Raptor Lake Refresh", "Raptor Lake")
                if model.startswith("Intel"):
                    socket = intel_detection(model, code)
                    if not socket and code == "Arrow Lake" and re.search(r"\bCore Ultra [579] 2\d{2}(?:K|KF|T|F)?(?: Plus)?$", model):
                        socket = "LGA1851"
                    if not socket and re.search(r"\bIntel Processor 30[01]T?$", model):
                        socket = "LGA1700"
                    if not socket:
                        continue
                elif model.startswith("AMD"):
                    socket = official_amd_cpus.get(key_for(model))
                    if not socket and not re.search(r"\b(?:Ryzen|Athlon (?:PRO )?[23]00|A(?:6|8|10|12)-9|PRO A[0-9]-9|Athlon X4 9)\b|\b(?:Athlon (?:PRO )?[23]00|A(?:6|8|10|12)-9|PRO A[0-9]-9|Athlon X4 9)", model):
                        continue
                else:
                    continue
                platform = platform_for(socket, codename=code, model=model)
                if socket and model.startswith("AMD"):
                    scope = "socket_from_official_name_match"
                else:
                    scope = "inferred_socket" if socket else "model_in_scope_socket_unresolved"
            elif category == "memory":
                speed = spec.get("Speed", "")
                if not re.match(r"DDR[345](?:-|$)", speed):
                    continue
                scope = "legacy_memory_check_board" if speed.startswith("DDR3") else "memory_check_board"
            stable_id = r.get("product_tag") or r.get("source_id")
            assert stable_id, model
            yield ("pcpp:" + str(stable_id), category, model, r.get("brand"), "retail", r.get("url"),
                   socket, platform, family, canonical_gpu(gpu_model) if gpu_model else None, scope,
                   spec, appearance(spec, r.get("image_url")))


def supplemental_rows(cache):
    for category in EXTRA_CATEGORIES:
        with (cache / (category + ".json")).open(encoding="utf-8") as stream:
            for row in json.load(stream):
                model = row["name"]
                spec = {k: v for k, v in row.items() if k not in ("name", "price", "price_per_gb")}
                fingerprint = hashlib.sha256(compact([category, model, spec]).encode()).hexdigest()[:20]
                yield ("docyx:" + fingerprint, category, model, None, "accessories", None, None,
                       None, None, None, "accessory_date_unspecified", cleaned(spec), appearance(spec))


def reference_row(origin, raw_id, category, name, vendor, spec, url=None, socket=None, platform=None, family=None, visual=None):
    return (origin + ":" + str(raw_id), category, name, vendor, origin, url, socket, platform, family,
            canonical_gpu(name) if category == "gpu" else None, spec, visual or {})


def amd_rows(cache):
    for category, source in (("cpu", "amd_cpu"), ("gpu", "amd_gpu")):
        page = (cache / (source + ".html")).read_text(encoding="utf-8")
        match = re.search(r'data-json="([^"]+)"', page)
        if not match:
            raise ValueError("AMD spec table format changed: " + source)
        items = json.loads(html.unescape(match.group(1)))["items"]
        for row in items:
            spec = cleaned({key: field.get("formatValue") for key, field in row["elements"].items()})
            name = text(spec.get("name"))
            if not name:
                continue
            url = row.get("productPages", {}).get("en")
            socket = family = None
            if category == "cpu":
                socket = next((socket_key(value) for value in spec.get("cpuSocket", []) if socket_key(value) in AMD_SOCKETS), None)
                if not socket:
                    continue
            else:
                family = gpu_family(name)
                if not family or spec.get("boardType") == ["Notebook"]:
                    continue
            raw_id = key_for(name)
            yield reference_row(source, raw_id, category, name, "AMD", spec, url, socket, platform_for(socket), family)


def intel_rows(cache):
    for filename in INTEL_FILES:
        with (cache / filename).open(encoding="utf-8-sig", newline="") as stream:
            for row in csv.DictReader(stream):
                model = text(row.get("Product"))
                code = text(row.get("Code Name"))
                socket = intel_detection(model, code, row.get("Sockets Supported", ""), row.get("Vertical Segment", ""))
                if not socket:
                    continue
                spec = cleaned(row)
                spec["snapshot_file"] = filename
                spec["socket_evidence"] = "declared" if row.get("Sockets Supported") not in EMPTY else "inferred_from_desktop_model_and_codename"
                name = model if model.startswith("Intel ") else "Intel " + model
                yield reference_row("intel_ark_mirror", key_for(model), "cpu", name, "Intel", spec,
                                    socket=socket, platform=platform_for(socket, codename=code, model=model))


def gpu_reference_rows(cache):
    raw = json.loads((cache / "gpu_specs.json").read_text(encoding="utf-8"))
    for row in raw:
        family = gpu_family(row["name"])
        context = " ".join(str(row.get(key) or "") for key in ("name", "generation", "busInterface"))
        if not family or re.search(r"\b(?:Mobile|Notebook|Laptop|MXM|IGP)\b", context, re.I):
            continue
        visual = cleaned({
            "dimensions_mm": cleaned({"length": row.get("length"), "reported_width": row.get("width")}) or None,
            "slot_description": row.get("slot"),
            "geometry_scope": "reference_board_when_reported",
        })
        spec = cleaned({key: val for key, val in row.items() if key not in ("url", "id", "name", "vendor", "manufacturer", "length", "width", "slot")})
        gpu_url = row.get("url")
        tpu_id = re.search(r"\.c(\d+)$", gpu_url or "")
        stable_id = "tpu-" + tpu_id.group(1) if tpu_id else row["id"]
        yield reference_row("gpu_specs", stable_id, "gpu", row["name"], row["manufacturer"], spec, gpu_url, family=family, visual=visual)

    cited = json.loads((cache / "nvidia_cited.json").read_text(encoding="utf-8"))
    sources = {record["id"]: record for record in cited["sources"]}
    for row in cited["gpus"]:
        segment = row["segment"]
        if row["vendor"] != "NVIDIA" or segment not in ("geforce-desktop", "workstation"):
            continue
        field = row["name"]
        name = field if isinstance(field, str) else field["value"]
        family = gpu_family(name) if segment == "geforce-desktop" else "nvidia.workstation"
        if not family:
            continue
        blob = compact(row)
        used = [source for source_id, source in sources.items() if compact(source_id) in blob]
        spec = {**row, "field_sources": used}
        yield reference_row("nvidia_cited", row["id"], "gpu", name, "NVIDIA", spec,
                            used[0]["url"] if used else None, family=family)


DDL = """
PRAGMA foreign_keys = ON;
CREATE TABLE sources (id TEXT PRIMARY KEY, details TEXT NOT NULL CHECK(json_valid(details)));
CREATE TABLE snapshots (
  file TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES sources(id),
  url TEXT NOT NULL, sha256 TEXT NOT NULL, bytes INTEGER NOT NULL
);
CREATE TABLE parts (
  id TEXT PRIMARY KEY, category TEXT NOT NULL, model TEXT NOT NULL, manufacturer TEXT,
  source_id TEXT NOT NULL REFERENCES sources(id), product_url TEXT, socket TEXT, platform_id TEXT,
  gpu_family TEXT, gpu_model_key TEXT, scope_status TEXT NOT NULL,
  parameters TEXT NOT NULL CHECK(json_valid(parameters)), appearance TEXT NOT NULL CHECK(json_valid(appearance))
);
CREATE TABLE reference_specs (
  id TEXT PRIMARY KEY, category TEXT NOT NULL, model TEXT NOT NULL, manufacturer TEXT NOT NULL,
  source_id TEXT NOT NULL REFERENCES sources(id), product_url TEXT, socket TEXT, platform_id TEXT,
  gpu_family TEXT, gpu_model_key TEXT,
  parameters TEXT NOT NULL CHECK(json_valid(parameters)), appearance TEXT NOT NULL CHECK(json_valid(appearance))
);
CREATE TABLE supporting_data (
  id TEXT PRIMARY KEY, path TEXT NOT NULL, payload TEXT NOT NULL CHECK(json_valid(payload))
);
CREATE INDEX idx_parts_category_model ON parts(category, model COLLATE NOCASE);
CREATE INDEX idx_parts_socket ON parts(socket, platform_id);
CREATE INDEX idx_parts_gpu ON parts(gpu_model_key, gpu_family);
CREATE INDEX idx_ref_category_model ON reference_specs(category, model COLLATE NOCASE);
CREATE INDEX idx_ref_gpu ON reference_specs(gpu_model_key, gpu_family);
CREATE VIEW part_coverage AS
  SELECT category, count(*) AS records,
    sum(json_extract(appearance, '$.preview_url') IS NOT NULL) AS with_image_url,
    sum(json_extract(appearance, '$.dimensions_mm') IS NOT NULL) AS with_dimensions,
    sum(product_url IS NOT NULL) AS with_product_url
  FROM parts GROUP BY category;
CREATE VIEW storage_classification AS
  SELECT id, model, parameters,
    CASE
      WHEN upper(json_extract(parameters, '$.Type')) = 'SSD' AND
           upper(coalesce(json_extract(parameters, '$.Interface'), '')) LIKE '%SATA%' THEN 'sata-ssd'
      WHEN upper(json_extract(parameters, '$.Type')) = 'SSD' AND
           (upper(coalesce(json_extract(parameters, '$.Interface'), '')) LIKE '%NVME%' OR
            lower(coalesce(product_url, '')) LIKE '%-nvme-%') THEN 'nvme-ssd'
      WHEN upper(json_extract(parameters, '$.Type')) = 'SSD' THEN 'ssd-interface-unresolved'
      WHEN upper(json_extract(parameters, '$.Type')) LIKE '%RPM%' OR
           upper(json_extract(parameters, '$.Type')) = 'HDD' THEN 'hdd'
      WHEN upper(json_extract(parameters, '$.Type')) IN ('SSHD', 'HYBRID') THEN 'hybrid'
      ELSE 'unresolved'
    END AS storage_type
  FROM parts WHERE category = 'internal-hard-drive';
CREATE VIEW gpu_reference_candidates AS
  SELECT p.id AS card_id, r.id AS reference_id
  FROM parts p JOIN reference_specs r ON p.gpu_model_key = r.gpu_model_key
  WHERE p.category = 'video-card' AND r.category = 'gpu';
"""


def curated_rows(families, vendor_details, supplements):
    for family in families["families"]:
        for model in family["models"]:
            spec = {"series": family["series"], "segment": family["segment"],
                    "architecture": family.get("architecture"), "silicon_hints": family.get("siliconHints"),
                    "sources": [families["sources"][key] for key in family["sourceIds"]],
                    "evidence_scope": "family_model_seed"}
            # The family IDs and chip names are curated from manufacturer and OEM documents.
            yield reference_row("gpu_family_register", family["id"] + ":" + key_for(model), "gpu", model,
                                family["vendor"], cleaned(spec), family=family["id"])
    for record in vendor_details["records"]:
        fields = ("dimensions_mm", "dimensions_scope", "color", "materials", "exterior",
                  "official_image_url", "official_gallery_url")
        visual = cleaned({key: record.get(key) for key in fields})
        spec = {key: value for key, value in record.items() if key not in fields}
        yield reference_row("vendor_detail_register", key_for(record["manufacturer"] + " " + (record["mpn"] or record["model"])),
                            record["category"], record["model"], record["manufacturer"], spec,
                            record.get("official_product_url"), visual=visual)
    for source_id, supplement in supplements.items():
        for record in supplement["records"]:
            yield reference_row(source_id, record["id"], record["category"], record["name"],
                                record["manufacturer"], record["parameters"], record["url"], record.get("socket"),
                                record.get("platform_id"), record.get("gpu_family"), record.get("appearance"))


def input_files(sources):
    direct = {"retail.jsonl": "retail", "amd_cpu.html": "amd_cpu", "amd_gpu.html": "amd_gpu",
              "gpu_specs.json": "gpu_specs", "nvidia_cited.json": "nvidia_cited"}
    for filename, source in direct.items():
        yield filename, source, sources[source]["url"]
    for category in EXTRA_CATEGORIES:
        yield category + ".json", "accessories", sources["accessories"]["url"].format(category=category)
    for filename in INTEL_FILES:
        yield filename, "intel_ark_mirror", sources["intel_ark_mirror"]["url"].format(file=filename)


def download_inputs(cache, inputs):
    def download(entry):
        filename, _, url = entry
        dest = cache / filename
        if dest.is_file():
            return
        tmp = dest.with_suffix(dest.suffix + ".pending")
        curl = shutil.which("curl")
        try:
            if curl:
                subprocess.run([curl, "--fail", "--location", "--silent", "--show-error", "--retry", "2",
                                "--retry-all-errors", "--max-time", "90", "--output", str(tmp), url], check=True)
            else:
                request = urllib.request.Request(url, headers={"User-Agent": "pc-hardware-catalog/1.0"})
                with urllib.request.urlopen(request, timeout=60) as response, tmp.open("wb") as stream:
                    shutil.copyfileobj(response, stream)
                    expected = response.headers.get("Content-Length")
                    if expected and stream.tell() != int(expected):
                        raise ValueError(f"Incomplete download: {url}")
            tmp.replace(dest)
        finally:
            tmp.unlink(missing_ok=True)

    cache.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(download, inputs))


def insert_rows(db, table, rows):
    # Supplemental records without unique product IDs can be byte-for-byte duplicates.
    deduped = {}
    for row in rows:
        old = deduped.get(row[0])
        if old is not None and old != row:
            raise ValueError(f"Conflicting {table} ID {row[0]}")
        deduped[row[0]] = row
    if not deduped:
        raise ValueError(f"No records for {table}")
    count = len(next(iter(deduped.values())))
    db.executemany(f"INSERT INTO {table} VALUES ({','.join('?' for _ in range(count))})",
                   ((*row[:-2], compact(row[-2]), compact(row[-1])) for row in deduped.values()))


def build(cache, output, sources, inputs):
    temporary = output.with_suffix(output.suffix + ".pending")
    temporary.unlink(missing_ok=True)
    from itertools import chain
    db = sqlite3.connect(temporary)
    try:
        db.executescript(DDL)
        db.executemany("INSERT INTO sources VALUES (?,?)", ((key, compact(value)) for key, value in sources.items()))
        for file, source, url in inputs:
            data = (cache / file).read_bytes()
            db.execute("INSERT INTO snapshots VALUES (?,?,?,?,?)", (file, source, url, hashlib.sha256(data).hexdigest(), len(data)))
        amd_references = list(amd_rows(cache))
        official_amd_cpus = {key_for(row[2]): row[6] for row in amd_references if row[1] == "cpu"}
        supplement_ids = ("manufacturer_supplement", "oem_gpu_details", "fit_details", "workstation_details")
        support_files = {"platforms": "platforms.json", "gpu-families": "gpu-families.json",
                         "vendor-details": "vendor-details.json", "godot-samples": "../catalog/hardware-samples.json",
                         "lga1151-board-evidence": "lga1151-board-evidence.json"}
        support_files.update((source.replace("_", "-"), sources[source]["path"]) for source in supplement_ids)
        support = {}
        for key, relative in support_files.items():
            support[key] = json.loads((ROOT / relative).read_text(encoding="utf-8-sig"))
            db.execute("INSERT INTO supporting_data VALUES (?,?,?)", (key, relative, compact(support[key])))
        board_evidence = support["lga1151-board-evidence"]["models"]
        insert_rows(db, "parts", chain(retail_rows(cache, official_amd_cpus, board_evidence), supplemental_rows(cache)))
        supplements = {source: support[source.replace("_", "-")] for source in supplement_ids}
        curated = curated_rows(support["gpu-families"], support["vendor-details"], supplements)
        insert_rows(db, "reference_specs", chain(amd_references, intel_rows(cache), gpu_reference_rows(cache), curated))
        db.execute("PRAGMA user_version = 1")
        db.commit()
        validate(db)
        platform_ids = {row["id"] for row in support["platforms"]["platforms"]}
        observed_platforms = {record[0] for record in db.execute(
            "SELECT DISTINCT platform_id FROM parts WHERE platform_id IS NOT NULL "
            "UNION SELECT DISTINCT platform_id FROM reference_specs WHERE platform_id IS NOT NULL")}
        assert observed_platforms <= platform_ids, observed_platforms - platform_ids
        report = {
            "schema_version": 1, "built_date": date.today().isoformat(),
            "parts": [dict(zip(("category", "records", "with_image_url", "with_dimensions", "with_product_url"), row))
                      for row in db.execute("SELECT * FROM part_coverage ORDER BY category")],
            "references": [dict(zip(("category", "source", "records"), row)) for row in db.execute(
                "SELECT category,source_id,count(*) FROM reference_specs GROUP BY category,source_id ORDER BY category,source_id")],
            "reference_rows_with_preview_url": db.execute("SELECT count(*) FROM reference_specs WHERE json_extract(appearance, '$.preview_url') IS NOT NULL OR json_extract(appearance, '$.official_image_url') IS NOT NULL").fetchone()[0],
            "reference_rows_with_dimensions": db.execute("SELECT count(*) FROM reference_specs WHERE json_extract(appearance, '$.dimensions_mm') IS NOT NULL").fetchone()[0],
            "sockets": dict(db.execute("SELECT socket,count(*) FROM parts WHERE category='motherboard' GROUP BY socket ORDER BY socket")),
            "lga1151_unresolved_board_count": db.execute("SELECT count(*) FROM parts WHERE scope_status='socket_group_unresolved' AND socket='LGA1151'").fetchone()[0],
            "lga1151_manufacturer_evidence_rows": db.execute("SELECT count(*) FROM parts WHERE socket='LGA1151' AND json_type(parameters, '$.manufacturer_chipset_evidence') IS NOT NULL").fetchone()[0],
            "cpu_part_sockets": dict(db.execute("SELECT coalesce(socket, 'unresolved'), count(*) FROM parts WHERE category='cpu' GROUP BY socket")),
            "storage_types": dict(db.execute("SELECT storage_type,count(*) FROM storage_classification GROUP BY storage_type")),
            "gpu_cards_with_reference_candidates": db.execute("SELECT count(DISTINCT card_id) FROM gpu_reference_candidates").fetchone()[0],
        }
    except BaseException:
        db.close()
        temporary.unlink(missing_ok=True)
        raise
    db.close()
    temporary.replace(output)
    return report


def validate(db):
    assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    assert db.execute("PRAGMA foreign_key_check").fetchall() == []
    counts = dict(db.execute("SELECT category, count(*) FROM parts GROUP BY category"))
    for category in ("motherboard", "cpu", "video-card", "memory", "internal-hard-drive", "cpu-cooler", "power-supply", "case", "case-fan"):
        assert counts.get(category, 0) > 100, category
    for model, platform in (("%Z170%", "intel.lga1151.100-200"), ("%Z390%", "intel.lga1151.300")):
        assert db.execute("SELECT count(*) FROM parts WHERE category='motherboard' AND model LIKE ? AND platform_id=?",
                          (model, platform)).fetchone()[0] > 0
    for chip in ("%gtx-1060%", "%rx-580%", "%rtx-5090%", "%rx-9070%", "%arc-b580%"):
        assert db.execute("SELECT count(*) FROM parts WHERE gpu_model_key LIKE ?", (chip,)).fetchone()[0] > 0, chip
        assert db.execute("SELECT count(*) FROM reference_specs WHERE gpu_model_key LIKE ?", (chip,)).fetchone()[0] > 0, chip
    for cpu in ("%6700k%", "%9900k%", "%12400f%", "%285k%", "%5800x3d%", "%9800x3d%"):
        assert db.execute("SELECT count(*) FROM reference_specs WHERE category='cpu' AND model LIKE ?", (cpu,)).fetchone()[0] > 0, cpu


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path(tempfile.gettempdir()) / "workbench-hardware-sources")
    parser.add_argument("--output", type=Path, default=ROOT / "hardware.sqlite3")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--offline", action="store_true", help="Use existing files or the bundled snapshot")
    mode.add_argument("--online", action="store_true", help="Download missing files from the sources instead of using the bundle")
    args = parser.parse_args()
    sources = json.loads((ROOT / "sources.json").read_text(encoding="utf-8-sig"))
    inputs = list(input_files(sources))
    if args.online:
        download_inputs(args.cache, inputs)
        report = build(args.cache, args.output, sources, inputs)
    elif all((args.cache / filename).is_file() for filename, _, _ in inputs):
        report = build(args.cache, args.output, sources, inputs)
    else:
        with tempfile.TemporaryDirectory(prefix="hardware-catalog-") as temp, zipfile.ZipFile(ROOT / "source-snapshots.zip") as archive:
            cache = Path(temp)
            for filename, _, _ in inputs:
                (cache / filename).write_bytes(archive.read(filename))
            report = build(cache, args.output, sources, inputs)
    args.output.with_name("coverage.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{sum(category['records'] for category in report['parts'])} parts, "
          f"{sum(category['records'] for category in report['references'])} reference records -> {args.output}")


if __name__ == "__main__":
    main()
