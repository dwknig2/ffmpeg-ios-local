# Native a-Shell handoff

1. In a-Shell, grant access to the source folder and create your bookmark using its folder/bookmark tools.
2. In Local Cut, select an a-Shell hardware target. Select **a-Shell bookmark** and enter the bookmark name. Select the same recording for preview, or enter its exact filename in the override field.
3. Adjust controls, review the generated command, then tap **Run in a-Shell**. Bookmark mode generates `jump 'bookmark' && ffmpeg ...`. The working directory is set explicitly because URL launches do not necessarily retain the current terminal directory.
4. Watch native progress and find the exported MP4 in the bookmarked folder. Return to the dashboard manually. Copy-command is available if iOS does not open the link.

The browser-picked file is not transferred. Its name must match a file accessible inside a-Shell, or you must supply an override path. A bookmark grants the shell access; it does not grant Safari the same filesystem permissions.

## Optional Shortcuts broker

Create a Shortcut named **Local Cut Export** (or enter another name in the dashboard). Configure it to receive the text input from the URL. Add a-Shell's **Execute Command** action, pass **Shortcut Input** as its command, and set execution to **In App** for FFmpeg. The dashboard's **Run via Shortcut** passes the fully quoted command as text. This is a user-created shortcut; no Shortcut is silently installed.

The initial broker passes a command only. You can extend the Shortcut with file selection, Put File/Get File, or sharing, but that extension must align filenames and directories with the generated command. Long exports should run in the foreground.

The launch buttons execute the reviewed command. Commands include overwrite handling; choose a unique output name for versions you want to keep. The native generator prevents an exact source/output name collision. The shell receives quoted literal filenames, bookmark names, and paths, including names containing spaces or apostrophes.

## References verified for this implementation

- a-Shell source: https://github.com/holzschu/a-shell/blob/master/a-Shell/SceneDelegate.swift — accepts percent-encoded `ashell://<command>`, decodes it, and executes it.
- URL scheme registration: https://github.com/holzschu/a-shell/blob/master/a-Shell/Info.plist and https://github.com/holzschu/a-shell/blob/master/a-Shell-mini-Info.plist
- Shortcuts integration: https://github.com/holzschu/a-shell#shortcuts — Execute Command, Put File/Get File, In App behavior.
- Apple URL format: https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios — `shortcuts://run-shortcut?name=...&input=text&text=...`.

URL generation is tested, but the actual cross-app launch and Shortcut behavior still require an iPhone test.
