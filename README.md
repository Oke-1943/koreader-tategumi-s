# koreader-tategumi-lite

[koreader-tategumi](https://github.com/m-tky/koreader-tategumi) のフォーク。縦書きの小説と右から左へめくるコミックを読むための機能だけを画面に出し、ほかの設定は「コマンド」に移した。対応機種はAndroid(arm64)とKindle(kindlehf)で、本家と同じ端末に入れても、アプリと設定は別々に保存される。

本家のREADMEは [doc/README.tategumi.md](doc/README.tategumi.md) にある。

## 使い方

- 本を開いているときに画面の中央をタップすると、画面の下側に設定パネルが開く。パネルの外をタップすると閉じる。
- 本棚では、画面右上のメニューボタンを押すと設定パネルが開く。

| 場面 | パネルの項目 |
| --- | --- |
| 小説 | 読書位置、文字の大きさ、行間、余白、組方向、書体、ルビの表示、ルビの大きさ、ルビの字間、ルビと本文の間、明るさ |
| コミック | 読書位置、めくる方向、表示(全体・横幅・余白を切る)、濃さ、明るさ |
| 本棚 | 表示、並び順、画面部品の大きさ、色、明るさ |

ルビと組方向の項目は、日本語など縦書きのある言語の本でだけ表示する。

パネルにない設定は「コマンド」から開く。「名前で検索して実行」には、日本語でも英語でも入力できる。

### 本を開く位置

最後のページを表示した状態で本を閉じると、次は表紙から開く。途中で閉じた本は続きから開く。

### 画面部品の大きさ

本家は画面の画素数だけで部品の大きさを決めるため、10インチ級の端末では部品が大きくなる。このフォークは画素密度も使い、6インチのKindleに近い実寸で表示する。好みに合わせる場合は、本棚のパネルの「画面部品の大きさ」で5段階から選ぶ。

## 導入

### Android

1. `koreader-tategumi-lite-<版>-android-arm64.apk` を端末にコピーして開く。
2. アプリ「Tategumi」を起動し、ファイルへのアクセスを許可する。

設定は内部ストレージの `koreader-lite` に保存される。

### Kindle

脱獄(jailbreak)とKUALの導入が済んでいる必要がある。

1. KindleをPCにつなぎ、`koreader-tategumi-lite-<版>-kindlehf.zip` の中身をKindleの最上位のフォルダに展開する。
2. PCから取り外し、KUALから起動する。

## ビルド

描画エンジンなどのネイティブ部分は、本家の配布物に入っているものをそのまま使い、Luaの部分だけを差し替える。必要なものはPython 3で、Android用には7z、Java、Android SDKのbuild-toolsも要る。

```sh
python tools/lite/package.py kindle <本家のkindlehf.zip> <出力.zip>
```

```sh
LITE_KEYSTORE_PASS=<鍵のパスワード> python tools/lite/package.py android <本家のarm64.apk> <出力.apk> --build-tools <フォルダ> --keystore <鍵>
```

更新版のAPKは、前の版と同じ鍵で署名しないと上書きで導入できない。版の番号は `tools/lite/VERSION` に書く。

## 本家から変えたところ

- フォーク固有のコードは `frontend/lite/` にまとめた。上流のファイルへの変更は、そこを呼び出す部分が中心である。
- 使わないプラグインは初回起動時に無効にする。「コマンド」の「プラグイン管理」で有効にできる。
- Wikipediaと翻訳の機能は、使うときに読み込む。
- 日本語以外の翻訳ファイルは配布物に入れていない。

## ライセンス

AGPL-3.0([COPYING](COPYING))。KOReaderとkoreader-tategumiの著作権表示を引き継ぐ。
