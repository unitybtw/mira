#!/bin/bash
# Filmin sesini -15 LUFS'a getirir: tek sabit kazanç ve tepe sınırlayıcı (iniş çıkışlar korunur).
set -e
in=out/mira-star-raw.mp4; out=out/mira-star-film.mp4
i=$(ffmpeg -hide_banner -i "$in" -vn -af ebur128 -f null - 2>&1 | awk '/I:/{v=$2} END{print v}')
g=$(awk -v i="$i" 'BEGIN{printf "%.2f", -15 - i}')
ffmpeg -loglevel error -y -i "$in" -c:v copy -af "volume=${g}dB,aresample=192000,alimiter=limit=0.8:attack=3:release=60:level=disabled,aresample=48000" -c:a aac -b:a 256k -movflags +faststart "$out"
echo "ölçülen $i LUFS, kazanç $g dB"
