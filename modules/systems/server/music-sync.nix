{
  config,
  lib,
  pkgs,
  ...
}:
let
  srcDir = "/mnt/ssd2/files/media/music";
  dstDir = "/mnt/ssd2/files/media/music-mp3";

  musicConvertScript = pkgs.writeShellApplication {
    name = "music-mp3-convert";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      ffmpeg
      gnused
    ];
    text = ''
      set -uo pipefail

      SRC="${srcDir}"
      DST="${dstDir}"

      if [ ! -d "$SRC" ]; then
        echo "Source directory not found: $SRC" >&2
        exit 1
      fi

      mkdir -p "$DST"
      errors=0

      # Convert lossless audio to LAME V2 VBR MP3 and copy existing MP3/M4A files
      while IFS= read -r -d "" file; do
        rel="''${file#"$SRC/"}"
        ext="''${rel##*.}"
        ext_lower="$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')"

        case "$ext_lower" in
          flac|wav|aiff|aif)
            out="$DST/''${rel%.*}.mp3"
            if [ ! -f "$out" ] || [ "$file" -nt "$out" ]; then
              mkdir -p "$(dirname "$out")"
              tmp="''${out%.mp3}.tmp.mp3"
              echo "Converting: $rel"
              if ffmpeg -nostdin -y -v error -i "$file" \
                -codec:a libmp3lame -qscale:a 2 \
                -map 0 -map_metadata 0 -id3v2_version 3 \
                "$tmp"; then
                mv -f "$tmp" "$out"
              else
                echo "Failed: $rel" >&2
                rm -f "$tmp"
                errors=1
              fi
            fi
            ;;
          mp3|m4a)
            out="$DST/$rel"
            if [ ! -f "$out" ] || [ "$file" -nt "$out" ]; then
              mkdir -p "$(dirname "$out")"
              echo "Copying: $rel"
              if ! cp -p "$file" "$out"; then
                echo "Failed copying: $rel" >&2
                errors=1
              fi
            fi
            ;;
          m3u|m3u8)
            # Place playlists directly at DST root for Sunbeam F1 Pro auto-discovery,
            # rewrite lossless extensions to .mp3, and normalize slashes.
            base="$(basename "''${file%.*}").m3u8"
            out="$DST/$base"
            if [ ! -f "$out" ] || [ "$file" -nt "$out" ]; then
              tmp="$DST/.$base.tmp"
              echo "Updating playlist: $base"
              if tr -d '\r' < "$file" \
                | sed -E \
                    -e 's|^file://||g' \
                    -e 's|\\|/|g' \
                    -e 's|\.(flac|wav|aiff|aif)$|.mp3|Ig' \
                > "$tmp"; then
                mv -f "$tmp" "$out"
              else
                echo "Failed updating playlist: $rel" >&2
                rm -f "$tmp"
                errors=1
              fi
            fi
            ;;
        esac
      done < <(find "$SRC" -path "$SRC/slskd-downloads/.incomplete" -prune -o -type f -print0)

      exit "$errors"
    '';
  };

  syncSdMusicScript = pkgs.writeShellApplication {
    name = "sync-sd-music";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      rsync
    ];
    text = ''
      set -uo pipefail

      SRC="${dstDir}"

      if [ ! -d "$SRC" ]; then
        echo "Converted music directory does not exist yet: $SRC" >&2
        echo "Run: sudo systemctl start music-mp3-sync" >&2
        exit 1
      fi

      total_size="$(du -sh "$SRC" | cut -f1)"
      total_files="$(find "$SRC" -type f | wc -l | tr -d ' ')"
      echo "Converted music library: $total_size ($total_files files)"

      if [ -d "/run/media" ]; then
        mounts="$(find /run/media -mindepth 2 -maxdepth 2 -type d 2>/dev/null || true)"
        if [ -n "$mounts" ]; then
          echo "Detected mounted media:"
          printf '  %s\n' "$mounts"
        fi
      fi

      if [ "$#" -ge 1 ]; then
        TARGET="$1"
      else
        printf "Enter SD card Music folder path (e.g. /run/media/mic/SDCARD/Music): "
        IFS= read -r TARGET
      fi

      # Strip trailing slash for clean checks
      TARGET="''${TARGET%/}"

      if [ -z "$TARGET" ]; then
        echo "No path entered. Aborted." >&2
        exit 1
      fi

      if [ ! -d "$TARGET" ]; then
        echo "Directory not found: $TARGET" >&2
        exit 1
      fi

      echo ""
      echo "Target space:"
      df -h "$TARGET"
      echo ""

      rc=0

      # Copy audio files, skipping files already on the SD card
      rsync -rtvh --modify-window=1 --ignore-existing \
        --exclude='/*.m3u8' --exclude='.DS_Store' --exclude='.Trashes' \
        "$SRC/" "$TARGET/" || rc=$?

      # Sync root .m3u8 playlists (updating if modified)
      shopt -s nullglob
      playlists=("$SRC"/*.m3u8)
      shopt -u nullglob
      if [ "''${#playlists[@]}" -gt 0 ]; then
        rsync -rtvh --modify-window=1 "''${playlists[@]}" "$TARGET/" || rc=$?
      fi

      echo ""
      if [ "$rc" -eq 0 ]; then
        echo "Done."
      else
        echo "Finished with errors (exit code $rc)." >&2
      fi
      exit "$rc"
    '';
  };
in
{
  systemd.tmpfiles.rules = [
    "d ${dstDir} 0775 root media - -"
  ];

  systemd.services.music-mp3-sync = {
    description = "Convert new music to LAME V2 MP3 mirror for SD card sync";
    after = [ "local-fs.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${musicConvertScript}/bin/music-mp3-convert";
      User = "root";
      Group = "media";
      UMask = "0002";
    };
  };

  systemd.timers.music-mp3-sync = {
    description = "Periodically convert new music to LAME V2 MP3 mirror";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2m";
      OnUnitActiveSec = "5m";
      Persistent = true;
    };
  };

  environment.systemPackages = [
    musicConvertScript
    syncSdMusicScript
  ];
}
