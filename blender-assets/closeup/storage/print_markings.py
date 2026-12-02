"""Rasterize the DIMM markings, anodised finish and SSD label for build_storage.py."""
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parent
INK = (220, 225, 228, 255)
SILVER = (159, 168, 174, 255)


def font(size, style):
    return ImageFont.truetype(style, size)


def markings():
    dimm = Image.new('RGBA', (1024, 256))
    d = ImageDraw.Draw(dimm)
    d.text((18, 2), 'KINGSTON', font=font(38, 'arialbd.ttf'), fill=SILVER, stroke_width=0)
    d.text((6, 33), 'FURY', font=font(176, 'arialbi.ttf'), fill=INK)
    d.polygon([(495, 151), (577, 69), (650, 69), (545, 151)], fill=SILVER)
    d.polygon([(555, 151), (619, 90), (649, 90), (581, 151)], fill=INK)
    d.text((690, 94), 'BEAST', font=font(76, 'arialbi.ttf'), fill=INK)
    d.text((715, 186), 'D D R 5', font=font(29, 'arialbd.ttf'), fill=SILVER)
    dimm.save(OUT / 'dimm_mark.png', optimize=True)

    spec = Image.new('RGB', (928, 208), (198, 201, 196))
    d = ImageDraw.Draw(spec)
    d.rounded_rectangle((3, 3, 924, 204), radius=12, outline=(125, 133, 129), width=3)
    d.text((24, 10), 'Kingston', font=font(52, 'arialbd.ttf'), fill=(28, 31, 34))
    d.text((24, 77), 'KF560C36BBEK2-32', font=font(42, 'arialbd.ttf'), fill=(25, 29, 30))
    d.text((24, 151), 'DDR5 UDIMM   /   16 GB', font=font(32, 'arial.ttf'), fill=(43, 49, 49))
    d.text((687, 130), 'FURY', font=font(44, 'arialbi.ttf'), fill=(62, 66, 66))
    spec.save(OUT / 'dimm_spec.png', optimize=True)

    # Fine, lengthwise variations in the finish survive only at close zoom.
    # Use a low-contrast, tileable sample to avoid moire at a distance.
    rng = Random(7700)
    metal = Image.new('RGB', (512, 256))
    values = []
    for row in range(256):
        offset = rng.gauss(0, 2.2)
        for col in range(512):
            variation = round(offset + rng.gauss(0, 1.1))
            values.append(tuple(c + variation for c in (56, 62, 67)))
    metal.putdata(values)
    metal.save(OUT / 'anodised_finish.png', optimize=True)

    drive = Image.new('RGB', (1408, 384), (30, 33, 36))
    d = ImageDraw.Draw(drive)
    d.polygon([(0, 0), (116, 0), (32, 384), (0, 384)], fill=(164, 44, 43))
    d.polygon([(80, 384), (225, 0), (293, 0), (146, 384)], fill=(47, 49, 51))
    d.text((155, 28), 'SAMSUNG', font=font(49, 'arialbd.ttf'), fill=INK)
    d.text((130, 67), '990', font=font(183, 'arialbd.ttf'), fill=INK)
    d.text((455, 92), 'PRO', font=font(147, 'arialbi.ttf'), fill=(224, 66, 60))
    d.text((158, 298), 'PCIe 4.0 NVMe M.2', font=font(34, 'arial.ttf'), fill=SILVER)
    d.line((860, 42, 860, 339), fill=(91, 93, 93), width=3)
    d.text((907, 32), 'SOLID STATE DRIVE', font=font(35, 'arialbd.ttf'), fill=INK)
    d.text((902, 91), '2 TB', font=font(88, 'arialbd.ttf'), fill=INK)
    d.text((909, 221), 'MZ-V9P2T0BW', font=font(34, 'arial.ttf'), fill=SILVER)
    d.text((909, 292), 'M.2 2280   /   M-KEY', font=font(28, 'arial.ttf'), fill=SILVER)
    drive.save(OUT / 'ssd_label.png', optimize=True)


if __name__ == '__main__':
    markings()
