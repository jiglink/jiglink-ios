# For apps that take their dependencies by CocoaPods, by git address:
#   pod 'Jiglink', :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => '0.1.0'
Pod::Spec.new do |s|
  s.name = 'Jiglink'
  s.version = '0.1.0'
  s.summary = 'Deep links that survive the install.'
  s.homepage = 'https://jiglink.com'
  s.license = { :type => 'MIT', :file => 'LICENSE' }
  s.author = 'Eventee s.r.o.'
  s.source = { :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_versions = ['5.10', '6.0']
  s.source_files = 'Sources/Jiglink/**/*.swift'
  s.resource_bundles = { 'Jiglink_Privacy' => ['Sources/Jiglink/PrivacyInfo.xcprivacy'] }
  s.frameworks = 'UIKit', 'Foundation'
  s.weak_frameworks = 'SwiftUI'
end
