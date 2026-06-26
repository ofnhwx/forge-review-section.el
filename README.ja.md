# forge-review-section

forge の PR バッファに、各レビュー (review submission) とそのインラインコメント・返信スレッドを並べた `Reviews` セクションを追加する Emacs パッケージ。データは `gh` CLI 経由で取得します。

## 機能

- **Reviews セクション**: forge の pullreq バッファに `Reviews` セクションを追加し、各レビューを時系列で表示
- **レビュー状態の色分け**: APPROVED / CHANGES_REQUESTED / DISMISSED / COMMENTED を色分けで表示
- **インラインコメント**: 各レビューに紐づくインラインコメントをファイル/行でまとめ、該当 diff hunk のスニペットとともに表示
- **返信スレッド**: レビューをまたぐ返信はルートコメントの下にインデントしたツリーとして表示
- **outdated マーカー**: `commit_id` が現在の HEAD と一致せず、紐づくインラインコメントに現役のものがないレビューには `(outdated)` を付与
- **JST 表示**: 投稿日時は Asia/Tokyo で表示
- **バッファローカルキャッシュ**: 取得データはバッファ単位でキャッシュされ、`M-x forge-review-section-refresh` で破棄して再取得できます

## 必要環境

- Emacs 28.1 以降
- [forge](https://github.com/magit/forge)
- [gh](https://cli.github.com/) CLI

## インストール

### 手動インストール

1. このリポジトリをクローンまたは `forge-review-section.el` をダウンロード
2. Emacs 設定に以下を追加:

```elisp
(add-to-list 'load-path "/path/to/forge-review-section")
(require 'forge-review-section)
(forge-review-section-mode 1)
```

### straight.el を使用

```elisp
(straight-use-package
 '(forge-review-section :type git :host github :repo "ofnhwx/forge-review-section"))
(forge-review-section-mode 1)
```

## 使い方

### 有効化

```elisp
(forge-review-section-mode 1)
```

有効化後、forge の pullreq バッファを開くと `/pulls/:n/reviews` と `/pulls/:n/comments` を非同期に取得し、バッファ末尾に `Reviews` セクションが追加されます。

### 手動コマンド

```elisp
;; グローバルモードのトグル (advice の add/remove)
M-x forge-review-section-mode

;; バッファローカルキャッシュを破棄して再取得
M-x forge-review-section-refresh
```

## カスタマイズ

### コメント範囲の前後に表示する context 行数

```elisp
(setq forge-review-section-diff-hunk-context-lines 3)
```

diff スニペットは `diff_hunk` の末尾 `range-size + N` 行を表示します (`range-size` は単行コメントなら 1、範囲選択コメントなら範囲の行数)。切り詰めた場合はファイル位置が分かるよう先頭に `@@` ヘッダが付与されます。

## ライセンス

GPL-3.0-or-later

## 作者

ofnhwx
