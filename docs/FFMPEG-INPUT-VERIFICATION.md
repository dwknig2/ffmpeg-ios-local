# Input timing and silent video exports

These additions follow the [Build 14 remediation candidate](BUILD-14-REMEDIATION.md). Keep Build 14 available for the isolated retest. All later builds inherit its fixes and still require physical qualification. The failed Build 13 result remains in force. Work on LCUT-008 through LCUT-010 is suspended. LCUT-011 remains open.

## iOS behavior

See [the menu guide](../ios/README.md#expert-input-options-and-menus). Expert FFmpeg has two option groups in the frozen recipe. Saved recipes default the new input text to empty. The graph validates input and output separately. Command preview and the execution plan use the same generator. One owned input follows the seek and input options. The duration limit and output arguments follow that input. The sole destination is staged. Apple and standard FFmpeg settings remain independent. Only identified 8-bit SDR sources qualify for the expert path.

Input rates accept positive rational, integer and decimal rates with 32-bit reduced components. The input allowlist also includes decoder threads 0–16, generation of missing PTS and disabling automatic rotation. The app rejects duplicates, input rate with video stream copy, extra files, seek overrides and unknown input flags. The rate menus edit only the selected option span. Quote handling preserves text around unrelated flags. The output rate can be chosen independently. Custom output commands still do not assert timing preservation. Source identity, stream checks, full decode, digest and exclusive publication are retained.

## Verification

| Build | Implementation | CI | Unit + UI | IPA artifact | Test artifact |
| --- | --- | --- | --- | --- | --- |
| 15 | e4f941dd5bbb9f4a97b52de4845926240e22cbb1 | [50427131401](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50427131401) | 130 + 2 | 17284312809 | 17284566848 |
| 16 | beb31664300b1a821bb50c0529baa7824721cedd | [50427563598](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50427563598) | 132 + 3 | 17285361956 | 17285535749 |
| 17 | 918a55049a714347114d6378d0d99a904f099b71 | [50428295488](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50428295488) | 133 + 3 | [17285731712](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50428295488/artifacts/17285731712) | 17285393998 |

| Build | Downloaded ZIP SHA-256 | Extracted IPA SHA-256 |
| --- | --- | --- |
| 15 | 564c17b92144c25effe7af1c4dc86cbda9db8a43e5cf0565f3142df85dfab6b9 | 7616ba767dbb80da150d16990dba789f94c406bf91dcd8a58eae2e99e5d18d81 |
| 16 | c9cce583260ef9218931faf3569de037c3357734d495c6e72a38de77fcf2725a | 3297388212d3326e0c0ac6573c745874bd62b2357952ad66bdcf2955de07ccb8 |
| 17 | 0aa288db80917a1038c462a563610855d5e197fcf1364cae144d865896cd7c0a | d993809f8052dbe56e0085a3e008c79c7ff5e1febe69ed980fdfca01ceb35283 |

Build 15 verifies exact positioning, invalid input rejection, persistence, frozen arguments, separately selected rates and actual decoded frame deltas. Build 16 adds scoped menu replacements, quoting, removal and a simulator UI selection and reset test. The UI fixture displays the actual Advanced FFmpeg form directly. The simulator cannot establish performance or Android camera compatibility.

Build 17 tests the high-quality video-only preset with a variable-cadence input on the bundled simulator encoder. At input 24 fps the decoded frame count equaled the original, every frame delta matched 24 fps within one nanosecond, and no audio stream remained. This is one fixture with sufficient output duration. Decoded frame count and cadence alone do not prove per-frame content fidelity.

All three runs passed the unsigned iPhoneOS build and package checks. Independent downloads matched Actions digests, CRCs, version and build, ARM64, both scene delegates, notices and all eight device framework hashes using the respective commit's verifier. Build 17 also excluded simulator launch flags, app signature resources and an embedded provisioning profile. The Build 14 native dependency and its open licensing obligations are unchanged. Local command generator and six promotion checks passed.

## Host-only timing and quality observations

Run `python tests/test_vfr_input_scope.py` with system FFmpeg, FFprobe and libx264. The host results and limitations are recorded in the menu guide. VBR and VFR are independent. Removing audio eliminates the need to maintain audio alignment. Input retiming still changes how fast motion plays. Slower rates can truncate the tail because the selected duration limit stays active. Compare a short test and the end of the full export with the original.

### Exploratory interpolation comparison

This experiment ran separately on Linux with FFmpeg 7.1.5 and temporary OpenCV 4.12.0. No new app dependency, feature flag or production execution path. No actual phone footage was supplied.

Start with 96 gray testsrc2 frames at 320×180 and 30 fps. For the pan cases horizontally roll the first frame by 3 or 14 pixels per frame. Scale gray values by 0.34 and add 8. Take only even frames, add independent Gaussian noise of standard deviation 12 using NumPy default_rng seed 42 and clamp to unsigned bytes. Compare estimates of the 47 omitted midpoints with the clean dim originals by mean absolute luma error. Lower is better. The flow estimate averages two half-distance backward samples with linear interpolation and reflected borders using forward and reverse Farnebäck fields (0.5 pyramid scale, 3 levels, window 15, 3 iterations, polynomial size 5, sigma 1.2, flags 0). This simple estimate has no occlusion handling.

| Synthetic motion | Repeat | Average neighbors | Optical flow |
| --- | ---: | ---: | ---: |
| Slow pan | 11.32 | 8.33 | 4.92 |
| Moving test pattern | 10.02 | 7.17 | 5.11 |
| Fast pan | 16.43 | 12.75 | 11.37 |

For a separate cut case, reverse the moving pattern horizontally for frames 33 through 64. Flow lost to averaging at both transitions. The clean reference rewards noise suppression as well as motion prediction. These errors do not measure perceived sharpness, recover lost exposure detail or establish the best algorithm. A later evaluation should use real dark footage, irregular time gaps, cuts, occlusions, blur and thermal measurements. No interpolation or device qualification is claimed.
