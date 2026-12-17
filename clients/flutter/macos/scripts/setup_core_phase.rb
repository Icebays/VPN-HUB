#!/usr/bin/env ruby
# Adds a "Bundle sing-box" build phase to the macOS Runner target that copies
# macos/Runner/core/sing-box (scripts/fetch-cores.sh macos) into
# VPN-HUB.app/Contents/Resources. Idempotent.
require 'xcodeproj'

project = Xcodeproj::Project.open(File.expand_path('../Runner.xcodeproj', __dir__))
app = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'
name = 'Bundle sing-box'
phase = app.shell_script_build_phases.find { |p| p.name == name } || app.new_shell_script_build_phase(name)
phase.always_out_of_date = '1'
phase.shell_script = <<~'SH'
  CORE="${SRCROOT}/Runner/core/sing-box"
  if [ ! -f "$CORE" ]; then
    echo "warning: sing-box core missing; run scripts/fetch-cores.sh macos"
    exit 0
  fi
  DEST="${TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH}/Resources"
  mkdir -p "$DEST"
  cp -f "$CORE" "$DEST/sing-box"
  chmod 755 "$DEST/sing-box"
  IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"
  codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$DEST/sing-box"
SH
app.build_configurations.each { |c| c.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO' }
project.save
puts 'macOS core phase ready'
