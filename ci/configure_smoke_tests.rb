require "xcodeproj"

project = Xcodeproj::Project.open("cpuY.xcodeproj")
app = project.targets.find { |target| target.name == "cpuY" }
ui_tests = project.new_target(:ui_test_bundle, "cpuYSmokeTests", :ios, "18.2")
ui_tests.add_dependency(app)
ui_tests.build_configurations.each do |config|
  config.build_settings.merge!(
    "GENERATE_INFOPLIST_FILE" => "YES",
    "PRODUCT_NAME" => "cpuYSmokeTests",
    "PRODUCT_BUNDLE_IDENTIFIER" => "com.cpuYteam.cpuY.SmokeTests",
    "SWIFT_VERSION" => "5.0",
    "TEST_TARGET_NAME" => app.name,
    "TARGETED_DEVICE_FAMILY" => "1,2"
  )
end
ui_tests.add_file_references([project.main_group.new_file("ci/CPUYSmokeTests.swift")])
project.save

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.set_launch_target(app)
scheme.add_test_target(ui_tests)
scheme.save_as(project.path, "cpuYSmoke", true)
