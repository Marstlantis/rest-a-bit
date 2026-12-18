#!/usr/bin/env python3
"""Slice the original PNG drawings into registration-aligned sprite frames."""
import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "Sources" / "RestABit" / "Assets"
CANVAS_WIDTH = 576
CANVAS_HEIGHT = 448
BODY_CENTER = 288
GROUND = 413
SHOULDER_POSES = (
    "warmup", "elbowCircles", "sideBend", "neckFlexion",
    "neckExtension", "cowFace", "elbowPulldown", "elbowOpenClose",
)


def encode_shoulder_pose(drawing, output):
    subprocess.run(["cwebp", "-quiet", "-q", "90", "-m", "6", "-metadata", "icc",
                    "-resize", "340", "340", drawing, "-o", output], check=True)


def prepare_shoulder_guide(source, destination):
    if destination.exists() or destination.is_symlink():
        raise SystemExit(f"Choose a new output directory: {destination}")
    drawings = [source / f"{pose}.png" for pose in SHOULDER_POSES]
    for drawing in drawings:
        if not drawing.is_file():
            raise SystemExit(f"Missing shoulder guide drawing: {drawing}")
        with drawing.open("rb") as file:
            header = file.read(24)
        if len(header) != 24 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
            raise SystemExit(f"Expected a PNG drawing: {drawing}")
        width, height = struct.unpack(">II", header[16:24])
        if width == 0 or width != height:
            raise SystemExit(f"Expected a square drawing: {drawing}")

    with tempfile.TemporaryDirectory(prefix="restabit-shoulder-", dir=destination.parent) as temp:
        staging = Path(temp) / "ShoulderGuide"
        staging.mkdir()
        for drawing in drawings:
            encode_shoulder_pose(drawing, staging / f"{drawing.stem}.webp")
        staging.rename(destination)


def prepare_practice_cards():
    art = ROOT / "Support" / "Art"
    practice = ASSETS / "PelvicPractice"
    practice.mkdir(exist_ok=True)
    # The 1774 x 887 sheet has two square cells. WebP requires even crop origins.
    for name, left in (("attentive", 0), ("relaxed", 886)):
        subprocess.run(["cwebp", "-quiet", "-lossless", "-m", "6", "-metadata", "icc",
                        "-crop", str(left), "0", "887", "887", "-resize", "296", "296",
                        art / "practice-pair.png", "-o", practice / f"{name}.webp"], check=True)
    shoulders = ASSETS / "ShoulderGuide"
    shoulders.mkdir(exist_ok=True)
    for source, pose in (("elbow-open", "elbowOpen"), ("neck-flexion", "neckFlexion"), ("cow-face", "cowFace")):
        encode_shoulder_pose(art / f"{source}.png", shoulders / f"{pose}.webp")
    subprocess.run(["cwebp", "-quiet", "-lossless", "-m", "6", "-metadata", "icc",
                    "-resize", "344", "0", art / "movement-stretch.png",
                    "-o", ASSETS / "stretch.webp"], check=True)


def prepare_progress_fox():
    progress = ASSETS / "ProgressFox"
    progress.mkdir(exist_ok=True)
    for pose in ("land", "gather", "run", "stand"):
        subprocess.run(["cwebp", "-quiet", "-q", "64", "-m", "6", "-sharp_yuv",
                        "-resize", "84", "0", ASSETS / f"{pose}.webp",
                        "-o", progress / f"{pose}.webp"], check=True)


def prepare_scenes():
    scenes = ASSETS / "Scenes"
    scenes.mkdir(exist_ok=True)
    for name in ("grove", "hills", "shore"):
        drawing = ROOT / "Support" / "Art" / "Scenes" / f"{name}.png"
        subprocess.run(["cwebp", "-quiet", "-m", "6", "-q", "94", "-sharp_yuv", "-metadata", "icc",
                        "-resize", "1152", "0", drawing, "-o", scenes / f"{name}.webp"], check=True)


def render_webp(arguments, destination, pixels=None):
    with tempfile.TemporaryDirectory(prefix="restabit-sprite-") as temp:
        rendered = Path(temp) / "sprite.png"
        subprocess.run(["ffmpeg", "-v", "error", "-y", *arguments, "-frames:v", "1",
                        "-pix_fmt", "rgba", rendered], input=pixels, check=True)
        subprocess.run(["cwebp", "-quiet", "-lossless", "-q", "100", "-m", "6", "-metadata", "icc",
                        rendered, "-o", destination], check=True)


def slice_sheet(path, poses, ground=GROUND, columns=3, rows=2, lift=None, scale=1):
    info = subprocess.check_output(
        ["ffprobe", "-v", "error", "-select_streams", "v:0",
         "-show_entries", "stream=width,height", "-of", "json", path]
    )
    dimensions = json.loads(info)["streams"][0]
    width, height = dimensions["width"], dimensions["height"]
    filters = []
    if scale != 1:
        width, height = round(width * scale), round(height * scale)
        filters = ["-vf", f"scale={width}:{height}:flags=lanczos"]
    rgba = subprocess.check_output(
        ["ffmpeg", "-v", "error", "-i", path, "-frames:v", "1",
         *filters, "-pix_fmt", "rgba", "-f", "rawvideo", "-"]
    )
    for index, (name, body_x) in enumerate(poses):
        if name is None:
            continue
        col, row = index % columns, index // columns
        left, right = col * width // columns, (col + 1) * width // columns
        top, bottom = row * height // rows, (row + 1) * height // rows
        occupied = [(x, y) for y in range(top, bottom) for x in range(left, right)
                    if rgba[(y * width + x) * 4 + 3] > 24]
        if not occupied:
            raise ValueError(f"{name}: artwork has no visible pixels")
        dx = BODY_CENTER - round(body_x * width)
        dy = ground - (lift or {}).get(name, 0) - max(y for _, y in occupied)
        min_x = max(left, min(x for x, _ in occupied) - 10)
        max_x = min(right, max(x for x, _ in occupied) + 11)
        min_y = max(top, min(y for _, y in occupied) - 10)
        max_y = min(bottom, max(y for _, y in occupied) + 11)
        if not (0 <= min_x + dx < max_x + dx <= CANVAS_WIDTH
                and 0 <= min_y + dy < max_y + dy <= CANVAS_HEIGHT):
            raise ValueError(f"{name}: drawing exceeds the registered canvas")
        canvas = bytearray(CANVAS_WIDTH * CANVAS_HEIGHT * 4)
        for y in range(min_y, max_y):
            start = (y * width + min_x) * 4
            destination = ((y + dy) * CANVAS_WIDTH + min_x + dx) * 4
            count = (max_x - min_x) * 4
            canvas[destination:destination + count] = rgba[start:start + count]
        render_webp(["-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{CANVAS_WIDTH}x{CANVAS_HEIGHT}",
                     "-i", "-", "-vf", "scale=344:-1:flags=lanczos"], ASSETS / f"{name}.webp", canvas)


if sys.argv[1:] == ["--practice-cards-only"]:
    prepare_practice_cards()
    raise SystemExit

if sys.argv[1:] == ["--progress-fox-only"]:
    prepare_progress_fox()
    raise SystemExit

if sys.argv[1:] == ["--scenes-only"]:
    prepare_scenes()
    raise SystemExit

if sys.argv[1:2] == ["--shoulder-guide-from"]:
    if len(sys.argv) != 4:
        raise SystemExit("Usage: prepare_art.py --shoulder-guide-from <square PNG directory> <new output directory>")
    prepare_shoulder_guide(Path(sys.argv[2]), Path(sys.argv[3]))
    raise SystemExit


slice_sheet(ROOT / "Support" / "Art" / "primary.png", [
    ("peek", 0.162), ("run", 0.500), ("gather", 0.818),
    ("brake", 0.139), ("look", 0.493), (None, 0.824),
])
extra = ROOT / "Support" / "Art" / "gestures.png"
if extra.is_file():
    slice_sheet(extra, [
        ("stand", 0.155), ("lookBack", 0.495), (None, 0.822),
        ("step", 0.161), (None, 0.494), ("land", 0.820),
    ])

slice_sheet(ROOT / "Support" / "Art" / "blink.png", [
    ("blinkOpen", 0.1855), ("blinkHalf", 0.5091), ("blinkClosed", 0.8327),
    ("blinkCrouch", 0.1895), ("blinkAir", 0.5098), ("blinkLand", 0.8346),
], ground=432)

slice_sheet(ROOT / "Support" / "Art" / "forward.png", [
    ("frontLeft", 0.157), ("frontGather", 0.408), ("frontRight", 0.659), ("frontStand", 0.909),
    ("rearLeft", 0.140), ("rearGather", 0.393), ("rearRight", 0.644), ("rearStand", 0.895),
], columns=4, lift={"frontGather": 22, "rearGather": 48})

slice_sheet(ROOT / "Support" / "Art" / "rear-turn.png", [
    ("rearTurnStart", 0.167), ("rearTurnMiddle", 0.500), ("rearLook", 0.838),
], rows=1, scale=0.56)

slice_sheet(ROOT / "Support" / "Art" / "drink.png", [
    ("drinkLower", 0.135), ("drinkSip", 0.469), ("drinkSwallow", 0.800),
], rows=1, scale=0.74)

render_webp(["-i", ROOT / "Support" / "Art" / "pond.png",
             "-vf", "crop=iw:315:0:391,scale=1140:-1:flags=lanczos"], ASSETS / "pond.webp")
prepare_practice_cards()

prepare_scenes()
prepare_progress_fox()
