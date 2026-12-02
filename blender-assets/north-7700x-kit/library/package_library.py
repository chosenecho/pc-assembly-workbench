"""Build the human-readable model index and portable Godot gallery from the validated catalog."""
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib
import json
import os
import sys

LIB = Path(__file__).resolve().parent
KIT = LIB.parent
ROOT = KIT.parent.parent
INDEX = KIT / "装机素材索引.md"
ARCHIVE = KIT / "装机模型素材库.zip"
GALLERY = ROOT / "assets/assembly_library"
PREVIEWS = LIB / "previews"


def local(path):
    if not path.startswith("res://"):
        raise ValueError(path)
    return ROOT / path[6:]


def link(label, path):
    relative = os.path.relpath(path, INDEX.parent).replace("\\", "/")
    return f"[{label}](<{relative}>)"


def size_text(dims):
    return " × ".join(f"{v:.3f}".rstrip("0").rstrip(".") for v in dims)


def main():
    catalog_path = GALLERY / "catalog.json"
    rows = json.loads(catalog_path.read_text(encoding="utf-8"))["assets"]
    groups = defaultdict(list)
    files = {catalog_path, LIB / "spec.json", LIB / "bake_assets.gd", Path(__file__), KIT / ".gdignore",
             KIT / "parts_manifest.json", KIT / "accessories/accessories_manifest.json", ROOT / "catalog/hardware-samples.json"}
    for row in rows:
        groups[row["category"]].append(row)
        glb = local(row["glb"])
        if hashlib.md5(glb.read_bytes()).hexdigest() != row["glb_md5"]:
            raise ValueError(f"Changed model: {glb}")
        files.update([glb, local(row["blend"]), local(row["scene"])])
    spec = json.loads((LIB/"spec.json").read_text(encoding="utf-8"))
    if set(spec["groups"]) - {r["group"] for r in rows}:
        raise ValueError("Missing groups")
    for group in spec["groups"]:
        directory = LIB / group
        files.add(directory / "manifest.json")
        for ext in ("*.py", "*.md", "*.json"):
            files.update(directory.glob(ext))
        files.update(directory.glob("*preview.png"))
        files.update(directory.glob("*preview.jpg"))
        textures = directory / "textures"
        if textures.exists():
            files.update(p for p in textures.rglob("*") if p.is_file())
        probe = directory / "godot-check"
        if probe.exists():
            files.update(p for p in probe.iterdir() if p.is_file() and p.suffix in {".gd", ".godot"})
    north = KIT.parent / "fractal-north"
    files.update(north.glob("*.blend"))
    files.add(north / ".gdignore")
    existing_images = [LIB / "gallery.png", KIT / "north_7700x_overview.png", KIT / "north_7700x_small_parts.png",
                       KIT / "accessories/screw_types.png", KIT / "accessories/fan_sizes.png",
                       north / "fractal_north_front.png", north / "fractal_north_rear.png"]
    sheets = sorted(PREVIEWS.glob("*.png"))
    expected_sheets = set(spec["groups"]) | {"overview"}
    missing_sheets = expected_sheets - {p.stem for p in sheets}
    if missing_sheets:
        raise ValueError(f"Missing rendered preview sheets: {sorted(missing_sheets)}")
    files.update(existing_images + sheets)
    files.update(p for p in (GALLERY / "gallery").glob("*") if p.suffix in {".gd", ".tscn", ".uid"})
    new_count = sum(r["group"] in spec["groups"] for r in rows)
    intro = ["# 装机模型素材索引", "", f"按 Fractal North、B650 TOMAHAWK WIFI 和 Ryzen 7 7700X 的风冷工作台整理。共 {len(rows)} 个可单独取用的模型，其中 {new_count} 个为本轮新增。扩展设备与维护工具可按需要取用。", "",
             "## 打开与使用", "",
             "- 在游戏工程里双击根目录的「浏览装机素材.cmd」。在独立压缩包里，用 Godot 4.7 打开根目录的 `project.godot` 并按 F5 进入浏览器。",
             "- 按分类或名称筛选模型。拖动左键旋转，滚轮缩放，点「适配视图」回到完整视图。",
             "- 在 Godot 中将表中的 SCN 拖入场景树，在 Blender 中打开该分类的源工程或直接导入单件 GLB。Godot 和 GLB 使用米，Y 轴向上。表中为逐个转换网格顶点后计算的整体包围尺寸，单位毫米，按 X、Y、Z 排列。",
             "- 线束尺寸计入当前弯曲姿态，天线计入铰链姿态。标准接口、厂家标称尺寸和示意外形的依据分别记录在分类清单与素材浏览器的尺寸提示中。模组电源的线序以实物厂家资料为准。",
             "- AM5 四孔采用 54 × 90 mm。将新原厂塑料轨替换到既有主板时，沿板纵向把轨中心从 ±37 mm 调整到 ±45 mm。两条 SecuFirm2 安装桥的中央螺柱间距为 72 mm，与项目里的 NH-D15S 匹配。",
             "- 浏览器中的素材可独立实例化。游戏工作台继续使用其手势、动作判定与紧固进度逻辑。", "",
             "## 编辑源与预览", "",
             "| 分类 | 件数 | 可编辑 Blender 工程 | 规格与定位依据 |", "| --- | ---: | --- | --- |"]
    for category, items in groups.items():
        intro.append(f"| {category} | {len(items)} | {link(local(items[0]['blend']).name,local(items[0]['blend']))} | {link('分类清单',local(items[0]['manifest']))} |")
    intro.extend(["", "开放机箱的独立源工程保留原始分件与木饰纹理。" + link("Fractal North",north/"fractal_north_open.blend"), "", "### 渲染图版", ""])
    pictures = {"overview": "新增 92 件总览", "gallery": "素材浏览器实景", "north_7700x_overview": "整套主机", "north_7700x_small_parts": "主机小件", "screw_types": "紧固件规格", "fan_sizes": "风扇尺寸", "fractal_north_front": "机箱前侧", "fractal_north_rear": "机箱后侧"}
    pictures.update({key: value["title"] for key, value in spec["groups"].items()})
    for img in sorted(sheets, key=lambda p: p.stem != "overview") + existing_images:
        intro.append("- " + link(pictures.get(img.stem, img.stem), img))
    intro.extend(["", "## 单件清单", "", "同一螺丝、内存、风扇等通用模型可按数量重复实例化。点击名称打开 GLB，点击 SCN 查看原生场景。"])
    for category, items in groups.items():
        intro += ["", "### " + category, "", "| 模型 GLB | 用途 | 包围尺寸（毫米） | Godot |", "| --- | --- | --- | --- |"]
        for row in items:
            info = row["use"].replace("|", "／")
            intro.append(f"| {link(row['name'],local(row['glb']))} | {info} | {size_text(row['godot_size_mm'])} | {link('SCN',local(row['scene']))} |")
    INDEX.write_text("\n".join(intro) + "\n",encoding="utf-8")
    files.add(INDEX)
    if "--index-only" in sys.argv:
        return
    project = "\n".join(["config_version=5", "", "[application]", 'config/name="装机模型素材库"', 'config/features=PackedStringArray("4.7", "GL Compatibility")', 'run/main_scene="res://assets/assembly_library/gallery/gallery.tscn"', "", "[display]", "window/size/viewport_width=1152", "window/size/viewport_height=648", 'window/stretch/mode="canvas_items"', "", "[rendering]", 'renderer/rendering_method="gl_compatibility"', ""])
    readme = "# 装机模型素材库\n\n解压整个文件夹，用 Godot 4.7 导入本目录的 project.godot，按 F5 浏览。单个 GLB 可直接在 Blender 或其他支持 glTF 的工具中打开。\n\n[打开分类索引、预览图版与单件清单](<blender-assets/north-7700x-kit/装机素材索引.md>)\n"
    pending = ARCHIVE.with_suffix(".pending.zip")
    with ZipFile(pending,"w",compression=ZIP_DEFLATED,compresslevel=5) as z:
        z.writestr("project.godot", project.encode("utf-8"))
        z.writestr("README.md",readme.encode("utf-8"))
        for path in sorted(files):
            z.write(path,path.relative_to(ROOT).as_posix())
    with ZipFile(pending) as z:
        damaged = z.testzip()
        if damaged:
            raise IOError(damaged)
        names = set(z.namelist())
        for row in rows:
            for field in ("scene","glb","blend","manifest"):
                assert row[field][6:] in names, row[field]
    pending.replace(ARCHIVE)
    print(f"{len(rows)} assets / {len(groups)} categories / {len(files)+2} archived files / {ARCHIVE.stat().st_size} bytes")


if __name__ == "__main__":
    main()
