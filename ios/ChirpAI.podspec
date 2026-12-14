Pod::Spec.new do |s|
  s.name = 'ChirpAI'
  s.version = '1.0.0'
  s.summary = 'On-device AI for Chirp Journal (llama.cpp + Cactus engine).'
  s.homepage = 'https://chirp.magpiethebrand.com'
  s.license = { :type => 'GPL-3.0-or-later' }
  s.author = 'MAgPIE'
  s.source = { :path => '.' }
  s.platform = :ios, '15.0'
  # Built by scripts/build_ios_ai.sh (git-ignored).
  s.vendored_frameworks = 'Frameworks/ChirpAI.xcframework'
end
