# ES-7000H スキャン

EPSON ES-7000H（USB 接続）用の macOS スキャンアプリ。Homebrew の SANE（`scanimage`、epson2 バックエンド）を裏で動かす。
Rosetta も EPSON のドライバも使わない。

## 必要なもの

- Apple Silicon の Mac、macOS 14 以降（動作確認は macOS 27.3.1）
- `brew install sane-backends`

## ビルド

`./build.sh` で `dist/ES-7000H スキャン.app` ができる。Command Line Tools だけでよい。

アイコンを変えるときは `tools/make-icon.swift` を直して `swift tools/make-icon.swift` を実行し、ビルドし直す。

## テスト

```
swift build
.build/debug/SmokeTest Resources/sane.d /tmp/es7000h-test              # スキャナなし
.build/debug/SmokeTest Resources/sane.d /tmp/es7000h-test --hardware   # 実機。原稿を載せて実行、約 40 秒
```

## 構成

- `Sources/ScanKit/Scanimage.swift` — scanimage の起動、進捗、中止（SIGINT を 1 回だけ送る）
- `Sources/ScanKit/ImageExporter.swift` — PDF / PNG / JPEG / TIFF への書き出し
- `Sources/ScanKit/ScannerModel.swift` — 画面の状態
- `Sources/ScanKit/PreviewCanvas.swift` — 範囲の選択
- `Resources/sane.d` — epson2 の USB だけを探す設定。ネットワーク探索をしないので検出が速い

解像度は光学解像度の 600dpi まで。色は sRGB とみなして保存する。

## ライセンス

[MIT](LICENSE)。SANE はこのリポジトリに含まず、別途インストールしたものを別プロセスとして呼び出す。SANE には SANE 自身のライセンスが適用される。
