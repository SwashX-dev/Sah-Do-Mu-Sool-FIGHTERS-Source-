"""Marks every music track as looping in its Godot .import file (keeps the uid). Run after generating, before Tools/gd.sh import."""
import pathlib
import re
for p in sorted((pathlib.Path(__file__).resolve().parents[2] / "Source/Audio/Music").glob("*.ogg")):
    i = p.with_name(p.name + ".import")
    s = i.read_text(encoding="utf8") if i.exists() else '[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n\n[deps]\n\n[params]\n\nloop=true\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n'
    i.write_text(re.sub(r"^loop=\w+", "loop=true", s, flags=re.M), encoding="utf8", newline="\n")
    print("loop", p.name)
