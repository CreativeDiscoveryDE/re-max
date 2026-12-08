#!/bin/sh
# Wandelt das Original-Intro (MVE, 432x320, 15 Bilder/s) nach Ogg Theora für Godot um.
# Größe bleibt original – vergrößert und mit Zeilensprung gezeigt wird erst im Spiel (scenes/intro).
# Aufruf aus max_projekt/:  sh tools/convert_movies.sh
set -e
mkdir -p re-m.a.x/assets/movies
ffmpeg -v error -y -i original/MAXINT.MVE -c:v libtheora -q:v 8 -pix_fmt yuv420p \
	-c:a libvorbis -q:a 5 -ar 44100 re-m.a.x/assets/movies/maxint.ogv
