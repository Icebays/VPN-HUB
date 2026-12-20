#!/usr/bin/env ruby
# Adds the PacketTunnel network extension target to Runner.xcodeproj and
# sets the bundle id / App Group. Idempotent: re-run it to change ids.
#
#   gem install xcodeproj
#   BUNDLE_ID=com.example.vpnhub TEAM_ID=ABCDE12345 ruby ios/scripts/setup_packet_tunnel.rb
#
# The extension links ios/Frameworks/Vpnhubcore.xcframework and
# ios/Frameworks/HevSocks5Tunnel.xcframework (ios/scripts/build-frameworks.sh).
require 'xcodeproj'

ios_dir = File.expand_path('..', __dir__)
project = Xcodeproj::Project.open(File.join(ios_dir, 'Runner.xcodeproj'))
bundle_id = ENV.fetch('BUNDLE_ID', 'com.icebays.vpnhub')
app_group = ENV.fetch('APP_GROUP', "group.#{bundle_id}")
team_id = ENV['TEAM_ID']

app = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'
ext = project.targets.find { |t| t.name == 'PacketTunnel' }

unless ext
  ext = project.new_target(:app_extension, 'PacketTunnel', :ios, '15.0', nil, :swift)
  %w[Debug Release Profile].each do |name|
    next if ext.build_configurations.any? { |c| c.name == name }
    ext.add_build_configuration(name, name == 'Debug' ? :debug : :release)
  end

  group = project.main_group.find_subpath('PacketTunnel', true)
  group.set_source_tree('<group>')
  group.set_path('PacketTunnel')
  ext.add_file_references([group.new_reference('PacketTunnelProvider.swift')])
  group.new_reference('Info.plist')
  group.new_reference('PacketTunnel.entitlements')

  frameworks = project.frameworks_group
  ne = frameworks.new_file('System/Library/Frameworks/NetworkExtension.framework', :sdk_root)
  ext.frameworks_build_phase.add_file_reference(ne, true)
  %w[Vpnhubcore HevSocks5Tunnel].each do |name|
    ref = frameworks.new_reference("Frameworks/#{name}.xcframework")
    ref.source_tree = 'SOURCE_ROOT'
    ext.frameworks_build_phase.add_file_reference(ref, true)
  end

  # Runner embeds the extension; the phase must run before Flutter's
  # "Thin Binary" script or Xcode reports a dependency cycle.
  app.add_dependency(ext)
  embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
  embed.name = 'Embed Foundation Extensions'
  embed.symbol_dst_subfolder_spec = :plug_ins
  embed.add_file_reference(ext.product_reference, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  thin = app.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
  thin ? app.build_phases.insert(thin, embed) : app.build_phases << embed
end

# Runner sources and entitlements.
runner_group = project.main_group.find_subpath('Runner', false)
%w[VpnCorePlugin.swift GlassTabBar.swift].each do |name|
  next if app.source_build_phase.files_references.any? { |r| r.path == name }
  app.add_file_references([runner_group.new_reference(name)])
end
unless runner_group.files.any? { |r| r.path == 'Runner.entitlements' }
  runner_group.new_reference('Runner.entitlements')
end

# new_target links Foundation via an SDK-version path; it is implicit anyway.
ext.frameworks_build_phase.files.select { |f| f.file_ref&.path.to_s.include?('Foundation.framework') }.each do |f|
  ext.frameworks_build_phase.remove_build_file(f)
end
project.files.select { |f| f.path.to_s.include?('SDKs/iPhoneOS') && f.referrers.none? { |r| r.is_a?(Xcodeproj::Project::Object::PBXBuildFile) } }
       .each(&:remove_from_project)

generated = project.files.find { |f| f.path.to_s.end_with?('Generated.xcconfig') }
project.build_configurations.each { |c| c.build_settings['APP_GROUP'] = app_group }

app.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = bundle_id
  s['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
  s['DEVELOPMENT_TEAM'] = team_id if team_id
end

ext.build_configurations.each do |c|
  # Only FLUTTER_BUILD_NAME/NUMBER; the Runner xcconfigs would pull in Pods.
  c.base_configuration_reference = generated if generated
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = "#{bundle_id}.PacketTunnel"
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'PacketTunnel/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'PacketTunnel/PacketTunnel.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SWIFT_VERSION'] = '5.0'
  s['SKIP_INSTALL'] = 'YES'
  s['ENABLE_BITCODE'] = 'NO'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['OTHER_LDFLAGS'] = ['$(inherited)', '-lresolv', '-framework', 'UIKit'] # libbox uses UIDevice
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['DEVELOPMENT_TEAM'] = team_id if team_id
end

project.save
puts "PacketTunnel target ready (bundle #{bundle_id}, app group #{app_group})"
