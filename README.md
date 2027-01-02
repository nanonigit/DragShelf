<img src="Resources/DragShelfIcon.png" alt="DragShelf" width="112">

# DragShelf

**Drag files between windows and apps, at your own pace.**

**ウィンドウを切り替えるときも、ファイルの受け渡しをスムーズに。**

<p align="center">
  <img src="assets/shelf-vertical.png" alt="DragShelf Vertical Shelf" height="260">&nbsp;&nbsp;
  <img src="assets/shelf-horizontal.png" alt="DragShelf Horizontal Shelf" height="220">
</p>

<p align="center">
  <img src="assets/settings-window.png" alt="DragShelf Settings" width="520">
</p>

<p align="center">
  <img src="assets/demo.gif" alt="DragShelf Demo" width="720">
</p>

[English](#english) · [日本語](#日本語)

## English

### A small shelf for easier drag and drop

DragShelf is a macOS utility for handing files from one window or app to another. It adds a place to set files aside while you prepare their destination.

When DragShelf detects a supported file drag, it reveals a compact shelf at your chosen screen corner or near the pointer. Drop your file onto it and let go of the mouse button. You can then bring another window forward, switch apps or Spaces, and find the destination without keeping a drag held down. When you are ready, drag the file from the shelf to where you need it.

Use it to keep a document handy while composing an attachment, prepare a file before opening an upload form, or gather files from different folders for later use. 

**Why it was built:** With the daily use of AI tools (ChatGPT, Claude, Cursor, Gemini, etc.), taking screenshots to give visual context and instructions has become a constant habit. DragShelf was created to make this frictionless—letting you instantly park freshly taken screenshots on a shelf, switch to your AI chat, and drop them right in without littering your desktop or losing your flow across multiple Spaces.

Parking stores a reference to the original file—not a new copy—and does not move or delete it.

### How to use it

1. Drag a local file or folder from Finder onto the shelf when it appears.
2. Release the mouse button and open the destination.
3. Drag the item from the shelf into a folder or an app that accepts files.

If the shelf does not appear automatically, you can show it manually from the menu-bar menu.

### Features

- **Adaptive vertical & horizontal floating shelf.** Choose between **Vertical List** (expands upward/downward) and **Horizontal Icons** (expands right/left) based on your screen corner, keeping the anchor corner and drop area fixed while resizing.
- **Whole-shelf drop target.** Drop files anywhere on the open shelf; while dragging external files, the entire shelf highlights as an active drop target.
- **Files you can recognize at a glance.** Supports image/PDF thumbnails, native macOS file & folder icons, customizable item sizes (Small / Medium / Large), maximum shelf size (30–90%), and middle-truncated filenames preserving extensions.
- **Multi-select, batch drag, reorder & Undo.** Use `⌘`-click, `Shift`-click, or `⌘A` to select multiple files, drag selected or all files out at once, reorder items inside the shelf, press `Delete` to remove, and `⌘Z` to undo.
- **Quick Look & Compact Idle mode.** Select a file in the floating shelf or the **Parked Items** tab and press **Space** for Quick Look (use arrow keys to step through files, Space/Esc to close). Enable **Compact When Idle** to shrink the shelf into a compact pill (`[Icon] N items`) when unused.
- **In-app GitHub updater.** Click **Check for Updates** in Settings to check GitHub Releases, verify SHA-256 and code signature, update the app bundle, and relaunch automatically.
- **A shelf that remembers its contents.** File references survive an app restart. Choose a limit of 5, 10, 25, 50, or 100 entries (default: 25); the oldest references leave the shelf when the limit is exceeded.
- **Safe removal.** Each × removes only the shelf entry, never the original file. Removing the last entry hides the shelf.
- **An unobtrusive place on your desktop.** Adjust transparency from 0–60%. The shelf stays in front while it holds files.
- **Startup and icon choices.** Enable launch at login and independently show or hide the menu-bar and Dock icons.
- **English or Japanese.** The app starts in English. Choose **Language / 言語** in Settings to switch immediately; your choice is remembered after restarting. Native macOS dialogs follow your system language.

### Settings and parked files

Open Settings from the shelf's `…` menu, the menu-bar menu, or by launching DragShelf from Applications—even when both icons are hidden. The `…` menu also offers quick switching for Vertical/Horizontal layout, corner position, item size, Select All, Undo, Remove All, About, and Quit.

Use **Settings** for layout (with visual expansion previews), corner position, item size (Small / Medium / Large), maximum shelf size (30–90%), transparency, thumbnails/filenames, auto-expand/shrink, compact idle mode, history limit, launch at login, in-app GitHub updates, and permission status. **Parked Items** lets you review, preview with **Space** (Quick Look), and remove file references with **Delete** or `×`.

Settings groups related choices under **Shelf Appearance**, **General**, **History**, and **Drag Detection**. Detailed permission troubleshooting is available through **Help**.

The language selector updates Settings, the shelf, and the menu-bar menu without resetting parked files or other preferences.

### Install

Requirements: **macOS 14 or later**. The current v0.3.2 download is for **Apple Silicon (arm64)** Macs.

**Signing notice & Gatekeeper:** DragShelf is free, open-source, and ad-hoc signed (without an Apple Developer ID certificate). On macOS Sonoma/Sequoia, Gatekeeper may display a prompt stating that the app *"is damaged and can't be opened"* or *"cannot be opened because the developer cannot be verified"*. 

To allow it, simply run this one-line command in Terminal:

```bash
xattr -cr /Applications/DragShelf.app
```

*(Or right-click `DragShelf.app` in Finder, choose **Open**, or allow it under **System Settings → Privacy & Security**).*

With the [dedicated Homebrew tap](https://github.com/nanonigit/homebrew-DragShelf):

```bash
brew tap nanonigit/dragshelf
brew install --cask dragshelf
```

Or download `DragShelf-0.3.2-macos-arm64.zip` from [GitHub Releases](https://github.com/nanonigit/DragShelf/releases), extract it, and put `DragShelf.app` in **Applications**.

### Permissions and current limitations

DragShelf currently accepts local files and folders. Arbitrary text, web URLs, non-file app content, clipboard recording, and promised downloads are not supported. It is not a backup or cloud drive: original files must remain available. Missing references remain listed as unavailable, and bookmarks may follow moved files but cannot guarantee recovery.

Automatic drag detection and receiving-app compatibility can vary. Full-screen and multi-display workflows still need broader hands-on testing.

DragShelf requests **Input Monitoring** at launch when it is not granted, to support drag detection. You control this permission in macOS; management shows the app's actual access check and active detection mode. An AppKit fallback may work without Input Monitoring. Manual shelf use remains available, and Quick Look needs no additional keyboard-monitoring permission.

Ad-hoc-signed updates can invalidate Input Monitoring access even when its switch still looks on. If management reports it as unavailable after an update, re-grant permission for the installed app in System Settings and restart DragShelf.

Launch at login starts the installed app quietly, without opening management. Its startup job has been tested in a running session, but a real logout/login still needs user confirmation. Before uninstalling, turn this option off in DragShelf.

For measured results and open checks—including cross-app drops, full-screen Spaces, multiple displays, and keyboard-focus return—see [verification.md](verification.md).

### Build from source

Requires Xcode/Swift with Swift Package Manager.

```bash
git clone https://github.com/nanonigit/DragShelf.git
cd DragShelf
swift test
bash script/build_and_run.sh --build-only
```

Copy the resulting `dist/DragShelf.app` to **Applications** and open it there. The build-only command does not restart an existing instance. Development and release procedures are in [design.md](design.md) and [verification.md](verification.md).

## 日本語

### ファイルの受け渡しに、小さな一時置きの棚を

DragShelf は、Mac のウィンドウやアプリの間でファイルを渡す操作を助けるユーティリティです。移動先を準備する間、ファイルを手元に置いておける棚を用意します。

対応するファイルのドラッグを検知すると、画面の四隅やカーソルの近くなど、指定した位置に小さな棚が現れます。そこへファイルを置けば、マウスのボタンを離せます。別のウィンドウを手前に出したり、アプリや Spaces を切り替えたりして、落ち着いて移動先を開いてください。準備ができたら、棚から目的の場所へドラッグして渡せます。

メールを書き始める前に添付する書類を置く。アップロード画面を開く前にファイルを用意する。別々のフォルダにあるファイルを集めておく。そんな場面で、棚がファイルの受け渡しの中継地点になります。

**開発のきっかけ（AIとのやり取りをスムーズに）:**  
ChatGPT や Claude、Cursor などの AI ツールを日常的に使うようになり、「画面のスクリーンショットを撮って AI に見せながら指示を出す」操作が激増しました。DragShelf はまさにその体験から生まれました。撮ったばかりのスクショをデスクトップに散らかすことなく棚にサッと一時退避し、別画面の AI チャットを開いてスムーズに放り込むことができます。

棚に保存するのは元ファイルへの参照だけで、置くときにファイル本体を複製・移動・削除することはありません。

### 基本の使い方

1. Finder からローカルのファイルやフォルダをドラッグし、現れた棚に置きます。
2. マウスのボタンを離し、移動先を開きます。
3. 棚から、ファイルを受け取れるフォルダやアプリへドラッグします。

棚が自動で現れない場合は、メニューバーのメニューから手動で表示できます。

### 主な機能

- **縦型・横型に自動拡張するフローティング棚。** 設置した画面の角に合わせて、縦型リスト（上／下方向へ拡張）と横型アイコン（右／左方向へ拡張）を切り替えられます。拡張時も設置角とドロップエリアの位置は固定されます。
- **棚全体でドロップ受け入れ。** 開いている棚のどこにドロップしてもファイルを追加でき、ファイルドラッグ中は棚全体がアクティブなドロップ領域として強調表示されます。
- **置いたファイルを見分けやすく。** 画像・PDF のサムネイルと macOS 標準アイコンに対応し、表示サイズ（小／中／大）や棚の最大サイズ（30〜90%）、サムネイル／ファイル名表示をカスタマイズできます。
- **複数選択・一括ドラッグ・並び替え・Undo。** `⌘`クリック／`Shift`クリック／`⌘A` で複数選択し、まとめてドラッグ・棚内並び替え・`Delete` での取り除き・`⌘Z` での取り消しが可能です。
- **Quick Look とコンパクト表示。** フローティング棚または管理画面「一時置き」でファイルを選択し、`Space` キーでクイックルック表示できます（矢印キーで前後切替、`Space` / `Esc` で閉じる）。未使用時に `[アイコン] N件` へ自動縮小するコンパクト表示にも対応しています。
- **アプリ内 GitHub アップデート。** 設定の「アップデートを確認」から GitHub Releases の最新版を確認し、SHA-256・署名検証のうえで自動更新＆再起動できます。
- **再起動しても棚の内容を保持。** 保存件数は 5／10／25／50／100 件から選べ、初期値は 25 件です。上限を超えると古い参照から棚を外します。
- **元ファイルを消さずに片付ける。** × で取り外すのは棚の項目だけです。最後の項目を取り外すと棚が隠れます。
- **作業に合わせた見た目。** 透明度は 0〜60% で調整でき、ファイルが入っている間は棚が手前に表示されます。
- **起動とアイコン表示を選択。** ログイン時起動を設定でき、メニューバーと Dock のアイコンはそれぞれ表示・非表示にできます。
- **英語・日本語を切替。** 初期表示は英語です。「設定」の **Language / 言語** で切り替えると、その場で反映され、再起動後も選択を維持します。macOS標準のダイアログはシステムの言語に従います。

### 設定と、置いたファイルの管理

棚右上の `…` メニュー、メニューバーのメニュー、または「アプリケーション」から DragShelf を起動して管理画面を開けます（両方のアイコンを隠していても設定に戻れます）。`…` メニューからは縦型／横型の切替、棚の位置、表示サイズ、すべて選択、取り消し、すべて取り除く、About、終了もすぐ操作できます。

「設定」では、展開方向プレビュー付きの棚レイアウト、四隅＋カーソル付近の配置、表示サイズ（小／中／大）、棚の最大サイズ（30〜90%）、透明度、サムネイル／ファイル名表示、自動拡張・縮小、未使用時のコンパクト表示、履歴件数、ログイン時起動、GitHub アップデート確認、入力監視の状態をまとめて管理できます。「一時置き」タブでは、行を選択して **Space キー** でクイックルック確認したり、**Delete キー** や `×` で棚から取り除いたりできます。

言語を変更すると、設定・棚・メニューバーの文言が切り替わります。一時置きしたファイルや他の設定は初期化しません。

設定項目は「棚の表示」「基本設定」「履歴」「ドラッグ検知」にまとめています。入力監視の詳しいトラブル対処は「ヘルプ」から確認できます。

### インストール

動作環境は **macOS 14 以降**（Apple Silicon / arm64）です。最新の v0.3.2 配布バイナリを利用できます。

**署名・起動について（Gatekeeperの回避）:** 本アプリはオープンソースのアドホック署名でビルドされているため、macOS のセキュリティ機能（Gatekeeper）により「壊れているため開けません」「開発元を検証できません」と警告される場合があります。その場合はターミナルで以下の1行を実行してください：

```bash
xattr -cr /Applications/DragShelf.app
```

*(または Finder でアプリを右クリックして「開く」を選択、または「システム設定 → プライバシーとセキュリティ」から「このまま開く」を許可してください)*

[専用 Homebrew tap](https://github.com/nanonigit/homebrew-DragShelf) を使う場合:

```bash
brew tap nanonigit/dragshelf
brew install --cask dragshelf
```

または、[GitHub Releases](https://github.com/nanonigit/DragShelf/releases) から `DragShelf-0.3.2-macos-arm64.zip` を取得し、展開した `DragShelf.app` を **「アプリケーション」**へ置きます。

### 権限と、現在の制限

現在対応するのはローカルのファイルとフォルダです。任意のテキストや Web の URL、ファイル以外のアプリ内コンテンツ、クリップボードの自動記録、未完了のダウンロードなどには対応していません。バックアップやクラウドストレージではないため、元ファイルは引き続き必要です。見つからない参照は利用不可として残り、移動したファイルはブックマークで追跡できる場合がありますが、復元を保証するものではありません。

ドラッグの自動検知や受け渡し先との相性には差があり、フルスクリーンや複数ディスプレイでの利用は追加の実機検証が必要です。

ドラッグ検知のため、未許可の場合は起動時に **入力監視**の許可を求めます。許可は利用者自身が macOS で操作するもので、管理画面にはアプリ側の実際の判定と検知方式を表示します。入力監視なしでも AppKit による代替方式が動く場合があります。棚の手動操作は引き続き利用でき、クイックルックのための追加のキーボード監視権限は不要です。

アドホック署名版では、更新後に入力監視のスイッチが ON のままでも許可が失われる場合があります。管理画面で未許可になっているときは、システム設定でインストール済みアプリへの許可を設定し直し、DragShelf を再起動してください。

ログイン時起動では、インストール済みアプリを管理画面なしで起動します。起動ジョブは動作中のセッションで検証していますが、実際のログアウト／ログイン後の確認はまだ必要です。アンインストール前には、DragShelf のこの設定をオフにしてください。

アプリ間の受け渡し、フルスクリーン、複数ディスプレイ、棚から離れた際のキーフォーカスなど、検証済みの範囲と未確認の項目は [verification.md](verification.md) に記録しています。

### ソースからビルド

Swift Package Manager を使える Xcode／Swift が必要です。

```bash
git clone https://github.com/nanonigit/DragShelf.git
cd DragShelf
swift test
bash script/build_and_run.sh --build-only
```

生成された `dist/DragShelf.app` を **「アプリケーション」**へコピーし、そこから開きます。`--build-only` は動作中のアプリを再起動しません。開発・配布の手順は [design.md](design.md) と [verification.md](verification.md) を参照してください。

---

Development notes / 開発記録: [Requirements / 要件](requirements.md) · [Design / 設計](design.md) · [Tasks / 作業項目](tasks.md) · [Verification / 検証記録](verification.md)

License / ライセンス: [MIT](LICENSE).
