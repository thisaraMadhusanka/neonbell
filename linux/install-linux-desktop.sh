#!/bin/sh
set -eu

bundle_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
binary="$bundle_dir/NEONBELL"
icon="$bundle_dir/data/flutter_assets/assets/icons/ic_launcher.png"

if [ ! -x "$binary" ]; then
  printf 'NEONBELL executable not found: %s\n' "$binary" >&2
  exit 1
fi

if [ ! -f "$icon" ]; then
  printf 'NEONBELL icon not found: %s\n' "$icon" >&2
  exit 1
fi

data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
applications_dir="$data_home/applications"
icons_dir="$data_home/icons/hicolor/96x96/apps"
desktop_file="$applications_dir/com.thisaramadhusanka.neonbell.desktop"
temporary_desktop_file="$desktop_file.tmp.$$"

mkdir -p "$applications_dir" "$icons_dir"
install -m 644 "$icon" "$icons_dir/neonbell.png"

escaped_binary=$(printf '%s' "$binary" | sed 's/[\\"]/\\&/g; s/%/%%/g')
trap 'rm -f "$temporary_desktop_file"' 0 HUP INT TERM
{
  printf '[Desktop Entry]\n'
  printf 'Name=NEONBELL\n'
  printf 'Comment=Phonk only. Cowbell loud.\n'
  printf 'Exec="%s"\n' "$escaped_binary"
  printf 'Icon=neonbell\n'
  printf 'Terminal=false\n'
  printf 'Type=Application\n'
  printf 'Categories=AudioVideo;Audio;Player;\n'
  printf 'StartupWMClass=com.thisaramadhusanka.neonbell\n'
} > "$temporary_desktop_file"
chmod 644 "$temporary_desktop_file"
mv -f "$temporary_desktop_file" "$desktop_file"

printf 'Installed NEONBELL desktop entry: %s\n' "$desktop_file"
