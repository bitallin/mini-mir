"""Encode a Godot Movie Maker PNG sequence (+ frame.wav) to an H.264 MP4.

Run inside Blender (no system ffmpeg is required). Two inputs are supported:

1. Godot Movie Maker MJPEG AVI (preferred, includes its audio track):
    blender --background --factory-startup --python-exit-code 1 \
        --python tools/warrior/encode_clip.py -- \
        --movie build/warrior-showcase/frames/solo/movie.avi \
        --out build/warrior-showcase/clips/solo_combo.mp4 \
        --fps 10 --width 960 --height 540 --start 480 --count 120
2. PNG sequence (`frame%08d.png`) + optional PCM `frame.wav` for audio.

`--start/--count` select a contiguous share of the source frames; audio is
kept aligned with the selected interval in both modes.
"""

import argparse
import glob
import os
import sys
import tempfile
import wave

import bpy


def slice_wav(source: str, offset_s: float, duration_s: float, target: str) -> str:
    with wave.open(source, "rb") as reader:
        rate = reader.getframerate()
        channels = reader.getnchannels()
        width = reader.getsampwidth()
        if width not in (1, 2, 4):
            return source
        start = int(max(0.0, offset_s) * rate)
        count = int(max(0.0, duration_s) * rate)
        reader.setpos(0)
        frames = reader.readframes(reader.getnframes())
    step = channels * width
    cut = frames[start * step:(start + count) * step]
    with wave.open(target, "wb") as writer:
        writer.setnchannels(channels)
        writer.setsampwidth(width)
        writer.setframerate(rate)
        writer.writeframes(cut)
    return target


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--frames", default="")
    parser.add_argument("--movie", default="")
    parser.add_argument("--out", required=True)
    parser.add_argument("--fps", type=int, required=True)
    parser.add_argument("--width", type=int, required=True)
    parser.add_argument("--height", type=int, required=True)
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--count", type=int, default=0)
    parser.add_argument("--audio", default="")
    parser.add_argument("--audio-offset-s", type=float, default=0.0)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])

    scene = bpy.context.scene
    scene.sequence_editor_create()
    strips = scene.sequence_editor.sequences
    temp_audio = ""
    if args.movie:
        if not os.path.isfile(args.movie):
            print(f"movie missing: {args.movie}", file=sys.stderr)
            return 1
        strip = strips.new_movie("clip", args.movie, 1, 1)
        total = int(strip.frame_final_duration)
        start = max(0, args.start)
        count = args.count if args.count > 0 else total - start
        count = min(count, max(0, total - start))
        if count <= 0:
            print("selected movie range is empty", file=sys.stderr)
            return 1
        if args.start > 0 and hasattr(strip, "frame_offset_end"):
            strip.frame_final_duration = start + count
        scene.frame_start = start + 1
        scene.frame_end = start + count
        print(f"movie strip {total} frames, rendering {start + 1}..{start + count}")
    else:
        files = sorted(glob.glob(os.path.join(args.frames, "frame*.png")))
        if not files:
            print(f"no frames in {args.frames}", file=sys.stderr)
            return 1
        selected = files[args.start:]
        if args.count > 0:
            selected = selected[:args.count]
        if not selected:
            print("selected frame range is empty", file=sys.stderr)
            return 1
        strip = strips.new_image("frames", selected[0], 1, 1)
        strip.frame_final_duration = len(selected)
        for path in selected[1:]:
            strip.elements.append(os.path.basename(path))
        if args.audio and os.path.isfile(args.audio):
            audio_path = args.audio
            offset = max(0.0, args.audio_offset_s)
            if offset > 0.0:
                handle, temp_audio = tempfile.mkstemp(suffix=".wav")
                os.close(handle)
                audio_path = slice_wav(args.audio, offset, len(selected) / float(args.fps), temp_audio)
            strips.new_sound("audio", audio_path, 2, 1)
        scene.frame_start = 1
        scene.frame_end = len(selected)
        count = len(selected)
    scene.render.resolution_x = args.width
    scene.render.resolution_y = args.height
    scene.render.resolution_percentage = 100
    scene.render.fps = args.fps
    scene.render.image_settings.file_format = "FFMPEG"
    scene.render.ffmpeg.format = "MPEG4"
    scene.render.ffmpeg.codec = "H264"
    scene.render.ffmpeg.constant_rate_factor = "HIGH"
    scene.render.ffmpeg.audio_codec = "AAC"
    scene.render.ffmpeg.audio_bitrate = 128
    scene.render.filepath = os.path.abspath(args.out)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    bpy.ops.render.render(animation=True)
    if temp_audio and os.path.exists(temp_audio):
        os.remove(temp_audio)
    print(f"encoded {count} frames -> {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
