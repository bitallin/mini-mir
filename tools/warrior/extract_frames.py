"""Extract still PNG frames from a Godot Movie Maker AVI via Blender VSE.

    blender --background --factory-startup --python-exit-code 1 \
        --python tools/warrior/extract_frames.py -- \
        --movie build/warrior-showcase/frames/solo/movie.avi \
        --out build/warrior-showcase/stills --frames 12,45,100

Frame numbers are 0-based indices into the movie (frame00000000 style), so
markers recorded as Engine.get_process_frames() line up with PNG names.
"""

import argparse
import os
import sys

import bpy


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--movie", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--frames", default="", help="comma-separated 0-based frame indices")
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--end", type=int, default=0)
    parser.add_argument("--step", type=int, default=1)
    parser.add_argument("--prefix", default="frame")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])

    frames = [int(x) for x in args.frames.split(",") if x.strip()]
    if not frames and args.end > args.start:
        frames = list(range(args.start, args.end, max(1, args.step)))
    if not frames:
        print("no frames selected", file=sys.stderr)
        return 1
    if not os.path.isfile(args.movie):
        print(f"movie missing: {args.movie}", file=sys.stderr)
        return 1
    os.makedirs(args.out, exist_ok=True)

    scene = bpy.context.scene
    scene.sequence_editor_create()
    strip = scene.sequence_editor.sequences.new_movie("clip", args.movie, 1, 1)
    total = int(strip.frame_final_duration)
    scene.render.resolution_x = 0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.film_transparent = False
    # Use the movie strip's own resolution for output; copying its dimensions.
    scene.render.resolution_x = strip.elements[0].orig_width if hasattr(strip.elements[0], "orig_width") else 960
    scene.render.resolution_y = strip.elements[0].orig_height if hasattr(strip.elements[0], "orig_height") else 540
    scene.render.resolution_percentage = 100
    scene.render.fps = 10
    scene.frame_start = 1
    scene.frame_end = total
    for index in frames:
        if index < 0 or index >= total:
            print(f"frame {index} out of range 0..{total - 1}", file=sys.stderr)
            return 1
        scene.frame_set(index + 1)
        scene.render.filepath = os.path.join(args.out, f"{args.prefix}{index:04d}.png")
        bpy.ops.render.render(write_still=True)
        print(f"extracted {index} -> {scene.render.filepath}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
