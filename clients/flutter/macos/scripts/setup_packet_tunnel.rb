#!/usr/bin/env ruby
# Turns the Mac project into the one for TestFlight: adds the PacketTunnel
# network extension (the iPhone app's, ios/PacketTunnel) and signs both for
# the Mac App Store. Run in CI before the archive (testflight.yml), never
# committed: the DMG is built from the project as it is and runs sing-box
# itself, which the App Store's sandbox does not allow. Idempotent.
#
#   gem install xcodeproj
#   TEAM_ID=ABCDE12345 ruby macos/scripts/setup_packet_tunnel.rb
#
# Links ios/Frameworks/*.xcframework (PLATFORM=macos ios/scripts/build-frameworks.sh).
require 'xcodeproj'

mac_dir = File.expand_path('..', __dir__)
project = Xcodeproj::Project.open(File.join(mac_dir, 'Runner.xcodeproj'))
bundle_id = ENV.fetch('BUNDLE_ID', 'com.icebays.vpnhub')
team_id = ENV.fetch('TEAM_ID')
# On the Mac a group that starts with the team's ID needs no registration
# and works on every version.
app_group = "#{team_id}.#{bundle_id}"

app = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'
minimum = project.build_configurations.first.build_settings['MACOSX_DEPLOYMENT_TARGET']

unless project.targets.any? { |t| t.name == 'PacketTunnel' }
  ext = project.new_target(:app_extension, 'PacketTunnel', :osx, minimum, nil, :swift)
  %w[Debug Release Profile].each do |name|
    next if ext.build_configurations.any? { |c| c.name == name }
    ext.add_build_configuration(name, name == 'Debug' ? :debug : :release)
  end
  # new_target links Cocoa via an SDK-version path; it is implicit anyway.
  ext.frameworks_build_phase.clear

  shared = project.main_group.find_subpath('PacketTunnel', true)
  shared.set_source_tree('SOURCE_ROOT')
  ext.add_file_references([shared.new_reference('../ios/PacketTunnel/PacketTunnelProvider.swift')])
  app.add_file_references([shared.new_reference('../ios/Runner/VpnCorePlugin.swift')])

  ne = project.frameworks_group.new_file('System/Library/Frameworks/NetworkExtension.framework', :sdk_root)
  [app, ext].each { |t| t.frameworks_build_phase.add_file_reference(ne, true) }
  %w[Vpnhubcore HevSocks5Tunnel].each do |name|
    ref = project.frameworks_group.new_reference("../ios/Frameworks/#{name}.xcframework")
    ref.source_tree = 'SOURCE_ROOT'
    ext.frameworks_build_phase.add_file_reference(ref, true)
  end

  app.add_dependency(ext)
  embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
  embed.symbol_dst_subfolder_spec = :plug_ins
  embed.add_file_reference(ext.product_reference, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end
ext = project.targets.find { |t| t.name == 'PacketTunnel' }

project.build_configurations.each { |c| c.build_settings['APP_GROUP'] = app_group }

signing = {
  'CODE_SIGN_STYLE' => 'Manual',
  'CODE_SIGN_IDENTITY' => 'Apple Distribution',
  'DEVELOPMENT_TEAM' => team_id,
}
app.build_configurations.each do |c|
  c.build_settings.merge!(signing).merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => bundle_id,
    'CODE_SIGN_ENTITLEMENTS' => 'Runner/TestFlight.entitlements',
    'PROVISIONING_PROFILE_SPECIFIER' => '$(VPNHUB_PROFILE_APP)',
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS' => '$(inherited) PACKET_TUNNEL'
  )
end

generated = project.files.find { |f| f.path.to_s.end_with?('Flutter-Generated.xcconfig') }
ext.build_configurations.each do |c|
  c.base_configuration_reference = generated
  c.build_settings.merge!(signing).merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => "#{bundle_id}.PacketTunnel",
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'INFOPLIST_FILE' => 'PacketTunnel/Info.plist',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'CODE_SIGN_ENTITLEMENTS' => 'PacketTunnel/PacketTunnel.entitlements',
    'PROVISIONING_PROFILE_SPECIFIER' => '$(VPNHUB_PROFILE_TUNNEL)',
    'MACOSX_DEPLOYMENT_TARGET' => minimum,
    'SDKROOT' => 'macosx',
    'SWIFT_VERSION' => '5.0',
    'SKIP_INSTALL' => 'YES',
    # What sing-box (Vpnhubcore) uses of the system.
    'OTHER_LDFLAGS' => ['$(inherited)', '-lresolv'] +
      %w[AppKit CoreFoundation CoreLocation CoreWLAN IOKit Security SystemConfiguration].flat_map { |f| ['-framework', f] },
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/../Frameworks', '@executable_path/../../../../Frameworks']
  )
end

project.save
puts "Mac project ready for TestFlight (bundle #{bundle_id}, app group #{app_group})"
