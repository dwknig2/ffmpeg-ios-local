default_platform(:ios)

platform :ios do
  lane :test do
    destination = ENV.fetch("IOS_SIMULATOR_DESTINATION") do
      UI.user_error!("Set IOS_SIMULATOR_DESTINATION to a simulator destination from simctl.")
    end

    run_tests(
      project: "ios/LocalCut.xcodeproj",
      scheme: "LocalCut",
      destination: destination,
      parallel_testing: false,
      result_bundle: true,
      result_bundle_path: "build/TestResults.xcresult",
      buildlog_path: "build/fastlane/logs",
      xcargs: "CODE_SIGNING_ALLOWED=NO"
    )
  end

  lane :unsigned_app do
    build_app(
      project: "ios/LocalCut.xcodeproj",
      scheme: "LocalCut",
      configuration: "Release",
      sdk: "iphoneos",
      destination: "generic/platform=iOS",
      derived_data_path: "build/device",
      skip_codesigning: true,
      skip_archive: true,
      skip_package_ipa: true,
      xcargs: "CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO"
    )
  end
end
