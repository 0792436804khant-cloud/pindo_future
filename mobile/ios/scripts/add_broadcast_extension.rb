# Adds the ReplayKit "BroadcastExtension" target (iOS screen sharing) to Runner.xcodeproj and
# embeds it in the app. Safe to run again: it does nothing once the target exists.
#
#   ruby ios/scripts/add_broadcast_extension.rb
#
# Needs the `xcodeproj` gem, which ships with CocoaPods (macOS only). CI runs it before each
# iOS build; on a Mac you can run it once and commit the updated project.
require 'xcodeproj'

NAME = 'BroadcastExtension'
BUNDLE_ID = 'com.pindofuture.pindoFutureMobile.BroadcastExtension'
SOURCES = %w[Atomic.swift DarwinNotificationCenter.swift SampleHandler.swift
             SampleUploader.swift SocketConnection.swift].freeze
OTHER_FILES = %w[Info.plist BroadcastExtension.entitlements BroadcastExtension.xcconfig README.md].freeze

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target not found')

# The app joins the App Group the extension writes the screen frames to.
runner.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

if project.targets.any? { |t| t.name == NAME }
  project.save
  puts "#{NAME} target already present."
  exit 0
end

ext = project.new_target(:app_extension, NAME, :ios, '15.0', nil, :swift)
ext.add_build_configuration('Profile', :release) unless ext.build_configurations.any? { |c| c.name == 'Profile' }

group = project.main_group.new_group(NAME, NAME)
SOURCES.each { |file| ext.source_build_phase.add_file_reference(group.new_reference(file)) }
refs = OTHER_FILES.to_h { |file| [file, group.new_reference(file)] }
ext.add_system_framework('ReplayKit')

ext.build_configurations.each do |config|
  config.base_configuration_reference = refs['BroadcastExtension.xcconfig']
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE_ID
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = "#{NAME}/Info.plist"
  s['CODE_SIGN_ENTITLEMENTS'] = "#{NAME}/BroadcastExtension.entitlements"
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SWIFT_VERSION'] = '5.0'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['ENABLE_BITCODE'] = 'NO'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
end

# Embed the .appex in the app's PlugIns folder, and build it whenever the app builds.
embed = runner.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(ext.product_reference, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
runner.add_dependency(ext)

# Flutter's "Thin Binary" script must run after the extension is embedded, otherwise Xcode
# reports a dependency cycle in Runner.
thin = runner.build_phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
runner.build_phases.move(embed, runner.build_phases.index(thin)) if thin

project.save
puts "Added #{NAME} target (#{BUNDLE_ID}) and embedded it in Runner."
