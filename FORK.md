# このフォークの構成と、本家（NeoFreeBird）の取り込み方

このフォークは、本家 [NeoFreeBird/app](https://github.com/NeoFreeBird/app) の `v7` に独自機能を足したものです。
本家の更新を取り込みやすくするため、独自の部分はなるべく本家のファイルの外に置いています。

## 置き場所

| 何を | どこに |
| --- | --- |
| 独自機能のコード | `src/Fork/`（`Core/`：データや保存、`Hooks/`：X へのフック、`Settings/`：設定画面） |
| 独自の文字列 | `layout/.../BHTwitter.bundle/en.lproj/Fork.strings` と `ja.lproj/Fork.strings` |
| 独自の設定項目 | `src/Fork/Core/ForkSettingsRegistry.m` |
| 設定項目の動作（ボタン、値の表示、切り替え時の処理） | `src/Fork/Settings/ForkSettingsUI.x` |
| 共有ヘルパー | `src/Fork/ForkHelpers.h/.m` |
| X のクラス宣言の追加 | `src/Fork/ForkHeaders.h` |
| ビルド設定の追加 | `fork.mk`（`Makefile` から読み込み） |

### 文字列

本家の `Localizable.strings` は、本家の内容のまま一切変更しません。
キーは、本家の表、`Fork.strings`、英語の順で探します（`src/Fork/Core/ForkStrings.x`）。

- 独自機能の文字列は、`en.lproj/Fork.strings` と `ja.lproj/Fork.strings` の両方に追加します。
- 本家の日本語訳がまだないキーは、`ja.lproj/Fork.strings` に訳を入れておきます。
  本家に訳が入れば、そちらが使われます。

### 設定項目

本家の設定一覧（`src/Core/BHTSettings.m`）の中身には手を入れていません。
一覧が作られるときに、`ForkSettingsRegistry.m` の項目を差し込みます。

- 差し込む位置は、「どのページの、どの項目の後か」で指定します（`@"after"` に key か titleKey を書きます）。
- 本家がその項目を消したり名前を変えたりした場合、差し込む項目はページの末尾に回ります。消えることはありません。

## 本家のファイルに残っている変更

どうしても本家のファイルを直す必要がある箇所は、すべて `NFB-FORK` という印を付けています。
`git grep -n NFB-FORK` で一覧できます。

| ファイル | 内容 |
| --- | --- |
| `Makefile` | `fork.mk` の読み込み 1 行 |
| `.github/workflows/build.yml` | Intel ランナーと最新 Xcode の選択、サブプロジェクトの SDK、scar のビルド、IPA の URL をシークレット `DECRYPTED_IPA_URL` から読む（ログでは伏せ字） |
| `src/Core/BHTSettings.m` | 独自の設定項目の差し込み（import と 1 行） |
| `src/Hooks/HookHelpers.h` | `Fork/ForkHelpers.h` の import 1 行 |
| `src/Headers/T1Headers.h` | `Fork/ForkHeaders.h` の import 1 行 |
| `src/Headers/BHHeaders.h` | タイムラインのフィルタ条件に、NG ワードと返信のプロパティを追加 |
| `src/Hooks/FeatureSwitches/FeatureSwitchRules.m` | 独自のフィーチャースイッチ規則の追加（import と 1 行） |
| `src/Hooks/FeatureSwitches/FeatureSwitches.m` | サイドバー編集の反映（数行）、`BHTSidebarPanelIsForcedHidden` |
| `src/Hooks/Timeline/Timeline.m` / `.x` | NG ワードとフォロー中の返信の非表示（`NFB-FORK BEGIN/END` の範囲と、その呼び出し） |
| `src/Hooks/WebLinks/WebLinks.x` | YouTube のリンクを YouTube アプリで開く（import と 2 か所） |

## 本家の更新を取り込む手順

1. 本家を取り込みます。

   ```sh
   git fetch upstream
   git merge upstream/v7
   ```

2. 衝突が起きるとしたら、上の表のファイルです。
   本家の変更を採用したうえで、`NFB-FORK` の行を残してください。
   `Localizable.strings` で衝突した場合は、本家の内容をそのまま採用します（`git checkout upstream/v7 -- <ファイル>`）。

3. 確認スクリプトを実行します。

   ```sh
   ./fork-check.sh
   ```

   スクリプトは次の点を確認します。
   - 本家のファイルのうち、どれに手を入れているか。
   - 本家の文字列ファイルが変更されていないか。
   - `Fork.strings` の英語と日本語でキーがそろっているか。
   - 本家の新しいキーのうち、日本語訳がないものはどれか。訳を `ja.lproj/Fork.strings` に足します。
   - 設定項目の差し込み位置が、本家の一覧にまだあるか。
   - `ForkHeaders.h` で宣言しているクラスを、本家も宣言し始めていないか。始めていたら、`ForkHeaders.h` から消します。

4. ビルドして、実機で確認します。

## 新しい機能を足すとき

- ファイルは `src/Fork/` に置きます（`.x` / `.m` は Makefile が自動で拾います）。
- 文字列は `Fork.strings` に、設定項目は `ForkSettingsRegistry.m` に、項目の動作は `ForkSettingsUI.x` に書きます。
- 本家のクラスや設定画面の動作を変えたいときは、本家のファイルを直さず、`src/Fork/` 側からフック（`%hook`）やカテゴリで足します。
  本家の設定画面のクラスも、X のクラスと同じようにフックできます。
- 本家のファイルを直すしかないときは、変更を最小限にして `NFB-FORK` の印を付け、この文書の表に追加します。
