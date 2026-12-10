#!/usr/bin/env python3
"""Make a 24-second MP4 with a unique frame number and second on each frame."""

import argparse
from pathlib import Path
import subprocess

FONT = {
    "0": ("111", "101", "101", "101", "111"),
    "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"),
    "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"),
    "5": ("111", "100", "111", "001", "111"),
    "6": ("111", "100", "111", "101", "111"),
    "7": ("111", "001", "010", "010", "010"),
    "8": ("111", "101", "111", "101", "111"),
    "9": ("111", "101", "111", "001", "111"),
    ":": ("000", "010", "000", "010", "000"),
}
COLORS = ((24, 54, 70), (73, 38, 70), (24, 67, 58), (81, 51, 27))
WIDTH, HEIGHT, FPS, SECONDS = 480, 270, 30, 24


def draw(frame, text, top, scale, color):
    left = (WIDTH - (len(text) * 4 - 1) * scale) // 2
    block = bytes(color) * scale
    for index, digit in enumerate(text):
        for row, pixels in enumerate(FONT[digit]):
            for column, pixel in enumerate(pixels):
                if pixel == "1":
                    x = left + (index * 4 + column) * scale
                    y = top + row * scale
                    for line in range(scale):
                        i = ((y + line) * WIDTH + x) * 3
                        frame[i:i + len(block)] = block


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    commands = [
        "ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{WIDTH}x{HEIGHT}", "-r", str(FPS), "-i", "-",
        "-f", "lavfi", "-i", r"aevalsrc=if(lt(mod(t\,1)\,0.035)\,0.24*sin(2*PI*880*t)\,0):s=48000:d=24",
        "-c:v", "libx264", "-g", str(FPS), "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-movflags", "+faststart", "-n", str(args.output),
    ]
    with subprocess.Popen(commands, stdin=subprocess.PIPE) as encoder:
        for number in range(FPS * SECONDS):
            second, within_second = divmod(number, FPS)
            frame = bytearray(bytes(COLORS[second % len(COLORS)]) * (WIDTH * HEIGHT))
            draw(frame, f"{second:02}:{within_second:02}", 57, 19, (249, 249, 237))
            draw(frame, f"{number:04}", 180, 9, (155, 229, 205))
            encoder.stdin.write(frame)
        encoder.stdin.close()
        if encoder.wait():
            raise SystemExit("FFmpeg could not encode the sync clip")


if __name__ == "__main__":
    main()
