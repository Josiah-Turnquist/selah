Pod::Spec.new do |s|
  s.name           = 'ScriptureText'
  s.version        = '1.0.0'
  s.summary        = 'Scripture rendered in a native text view with word-level selection and highlights'
  s.description    = s.summary
  s.license        = 'MIT'
  s.author         = 'Selah'
  s.homepage       = 'https://selah-api-production-2b51.up.railway.app/support'
  s.platforms      = { :ios => '16.4' }
  s.source         = { git: '' }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files   = '**/*.{h,m,swift}'
end
