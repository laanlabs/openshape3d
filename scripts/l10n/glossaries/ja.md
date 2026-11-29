# OpenShape 3D 用語集 — English → 日本語 (ja)

アプリ、Web アプリ、Web サイトで共通に使う訳語です。同じ英語には必ず同じ日本語を当てます。

## 表記ルール

- コマンド名・メニュー名・ボタン名は名詞または体言止め(「押し出し」「面を削除」「平面を追加」)。
- ステータス行・ヒント・エラーメッセージは です/ます 体。操作の案内は「〜をタップします」、対処の依頼は「〜してください」。
- 文中の句読点は全角(、。「」)。数字と英字は半角。英語の “%@” は「%@」。
- 英単語と日本語の間にはスペースを入れない(「APIキー」「STEPファイル」)。製品名 OpenShape 3D の中のスペースはそのまま。
- 数値と単位の間の半角スペースは英語にある場合のみ(「フィレット %@ mm」)。
- かっこは、ラベルや名前では半角「 (…)」、文(。で終わるもの)の中では全角「（…）」。
- 文に差し込まれる小文字の断片(union / subtract / intersect、nothing to fillet など)は名詞または句点なしの文にし、受ける側の文は「%@を行うには…」「%@に失敗しました: %@」のように名詞を受ける形にする。
- 助数詞は原則「個」(ボディ、面、エッジ、項目)、線分は「本」、順序は「1つ目/2つ目」。
- 英語の「A — B」は「A。B。」の2文に分けるか、理由を表す文に組み替える。
- 製品名・会社名・ファイル形式・規格・単位・軸名・キー記号は訳さない(OpenShape 3D、Claude、ChatGPT、FreeCAD、STEP、STL、3MF、DXF、MCP、API、ISO、ANSI、mm、°、X/Y/Z、⌘ ⇧ ⌥)。
- 図面の表題欄に印字される大文字ラベル(SCALE、DATE …)は JIS 製図の用語(尺度、日付 …)。

## 標準インターフェイス用語(Apple の日本語表記に準拠)

| English | 日本語 | 備考 |
|---|---|---|
| Cancel | キャンセル | |
| Done | 完了 | |
| OK | OK | |
| Save | 保存 | |
| Delete / Remove | 削除 | |
| Undo | 取り消す | |
| Redo | やり直す | |
| Cut | カット | クリップボード、および押し出しカット(履歴ラベル)の両方 |
| Copy | コピー | |
| Paste | ペースト | |
| Select All | すべてを選択 | |
| Duplicate | 複製 | |
| Rename | 名称変更 | |
| Share | 共有 | |
| Settings | 設定 | |
| Close | 閉じる | |
| Add | 追加 | |
| Edit | 編集 | |
| Apply | 適用 | |
| Reset | リセット | |
| Clear | 消去 | |
| Create | 作成 | |
| Replace | 置き換え | |
| Send | 送信 | |
| Stop | 停止 | |
| Try Again | 再試行 | 「やり直す」は Redo 専用 |
| Show / Hide | 表示 / 非表示 | |
| Search | 検索 | |
| Import | インポート | CAD ソフトの慣用に合わせる |
| Export | エクスポート | |
| Folder | フォルダ | |
| Untitled | 名称未設定 | |
| Appearance | 外観 | |
| Theme | テーマ | |
| Keyboard Shortcuts | キーボードショートカット | |
| Photos / Files | 写真 / ファイル | |
| Screenshot | スクリーンショット | |
| Version | バージョン | |
| Library | ライブラリ | |
| More | その他 | |

## アプリの構成要素

| English | 日本語 | 備考 |
|---|---|---|
| Design | デザイン | ギャラリーに並ぶ1件のドキュメント |
| Project | プロジェクト | 「Project」単独のキーはツール名「投影」を優先(下記) |
| Designs Gallery / gallery | デザインギャラリー / ギャラリー | |
| Sample Designs | サンプルデザイン | |
| Items | アイテム | 右側のアイテムパネル |
| History | 履歴 | |
| Feature | フィーチャー | |
| Roll Back | ロールバック | |
| Suppress / Unsuppress | 抑制 / 抑制解除 | |
| Variables | 変数 | |
| Expression | 式 | |
| Assistant / AI Assistant | アシスタント / AIアシスタント | |
| API key | APIキー | |
| Pairing Code | ペアリングコード | |
| Command Search | コマンド検索 | |
| Tool | ツール | |
| Tool palette / Toolbar | ツールパレット / ツールバー | |
| Symbol | シンボル | 再利用できるスケッチ要素のまとまり |
| Material | マテリアル | 表題欄の印字ラベル MATERIAL のみ「材質」 |
| Decal | デカール | |
| Environment | 環境 | |
| Visualization / Visualize | ビジュアライゼーション / ビジュアライズ | |
| Viewport | ビューポート | |
| Bug report | バグレポート | |

## ジオメトリ

| English | 日本語 | 備考 |
|---|---|---|
| Body | ボディ | |
| Solid | ソリッド | |
| Surface | サーフェス | |
| Sheet (open surface body) | シート | 図面の Sheet も「シート」 |
| Mesh | メッシュ | |
| Face | 面 | |
| Flat / planar face | 平らな面 | |
| Curved face | 曲面 | |
| Edge | エッジ | |
| Vertex | 頂点 | |
| Point | 点 | |
| Corner | 角 | |
| Plane | 平面 | |
| Construction plane | 構築平面 | |
| Ground plane | 地面 | |
| Midplane | 中立面 | |
| Axis | 軸 | |
| Sketch | スケッチ | |
| Profile | プロファイル | |
| Closed profile | 閉じたプロファイル | |
| Outline | 輪郭 | |
| Region | 領域 | |
| Sketch entity | スケッチエンティティ | |
| Construction (geometry) | コンストラクション | |
| Geometry | ジオメトリ | |
| Line | 線分 | |
| Arc | 円弧 | |
| Circle | 円 | |
| Ellipse | 楕円 | |
| Rectangle | 長方形 | |
| Polygon | 多角形 | |
| Spline | スプライン | |
| Fit Point / Control Point | フィット点 / 制御点 | |
| Text | テキスト | |
| Curve | 曲線 | |
| Path | パス | |
| Section (loft) | 断面 | |
| Box / Cylinder / Sphere / Cone | 直方体 / 円柱 / 球 / 円錐 | |
| Helix | ヘリックス | |
| B-rep | B-rep | |

## ツールとコマンド

| English | 日本語 | 備考 |
|---|---|---|
| Extrude | 押し出し | |
| Revolve | 回転押し出し | 「回転」は Rotate 専用 |
| Sweep | スイープ | |
| Loft | ロフト | |
| Fillet | フィレット | |
| Chamfer | 面取り | |
| Shell | シェル | |
| Draft | 抜き勾配 | |
| Push/Pull | プッシュ/プル | |
| Boolean | ブール演算 | |
| Combine | 組み合わせ | ショートカットのカテゴリ名 |
| Union | 結合 | |
| Subtract | 切り取り | |
| Intersect | 交差 | |
| New Body | 新規ボディ | |
| Move | 移動 | |
| Rotate | 回転 | |
| Translate | 平行移動 | |
| Scale | スケール | 表題欄の印字ラベル SCALE のみ「尺度」 |
| Transform | トランスフォーム | |
| Align / Alignment | 位置合わせ | |
| Mirror | ミラー | |
| Pattern | パターン | Linear = 直線状、Circular = 円形状 |
| Split | 分割 | |
| Offset | オフセット | |
| Trim | トリム | |
| Project (tool) | 投影 | |
| Imprint | インプリント | |
| Delete Face | 面を削除 | |
| Replace Face | 面を置換 | |
| Wrap / Emboss | ラップ / エンボス | |
| Insert | 挿入 | |
| Measure | 計測 | |
| Pin (measurement) | ピン留め | |
| Dimension | 寸法 | |
| Constraint / Constrain | 拘束 | |
| Auto-Constrain | 自動拘束 | |
| Modify | 修正 | |
| Construct | 構築 | |
| Select / Selection | 選択 | |
| Isolate | 分離 | |
| Heal | 修復 | |
| Rebuild | 再構築 | |
| End (extrude) | 終端 | Blind = ブラインド、Through All = 全貫通、Up To Next = 次の面まで |
| Total (extrude distance) | 合計 | |
| Chain / Single (offset) | チェーン / 単一 | |
| Annotation (sketch) | 注釈 | 図面の Note は「注記」 |
| Tool body (boolean) | ツールボディ | |
| Target (body / face) | ターゲット | |
| Extension (Claude Desktop) | 拡張機能 | |
| Orbit / Pan / Zoom | オービット / パン / ズーム | |
| Fit (view) | フィット | |
| Snap / Snapping | スナップ | |
| Gizmo | ギズモ | |

## スケッチ拘束

| English | 日本語 | 備考 |
|---|---|---|
| Coincident | 一致 | |
| Collinear / Colinear | 同一直線上 | |
| Concentric | 同心 | |
| Parallel | 平行 | |
| Perpendicular | 直交 | 「垂直」は Vertical 専用 |
| Horizontal | 水平 | |
| Vertical | 垂直 | |
| Tangent | 正接 | |
| Equal Length / Equal Radius | 等しい長さ / 等しい半径 | |
| Midpoint | 中点 | |
| Endpoint | 端点 | |
| Center | 中心 | |
| Symmetric / Symmetrical | 対称 | |
| Lock / Unlock | ロック / ロック解除 | |
| Fully defined | 完全拘束 | |

## 数値とプロパティ

| English | 日本語 | 備考 |
|---|---|---|
| Length | 長さ | |
| Distance | 距離 | |
| Angle | 角度 | |
| Radius / Diameter | 半径 / 直径 | |
| Area | 面積 | |
| Volume | 体積 | |
| Perimeter | 周長 | |
| Thickness | 厚さ | |
| Width / Height | 幅 / 高さ | |
| Size | サイズ | |
| Count | 個数 | |
| Spacing | 間隔 | |
| Pitch / Turns | ピッチ / 巻数 | |
| Sides | 辺数 | |
| Factor | 倍率 | |
| Setback | 面取り幅 | |
| Tolerance | 公差 | |
| Deviation | 偏差 | |
| Opacity | 不透明度 | |
| Roughness / Metallic | 粗さ / メタリック | |
| Position | 位置 | |
| Bounds | 境界ボックス | |
| Units | 単位 | Millimetres = ミリメートル ほか |

## ビューと表示

| English | 日本語 | 備考 |
|---|---|---|
| View | ビュー | |
| Front / Back | 正面 / 背面 | |
| Top / Bottom | 上面 / 底面 | |
| Left / Right | 左 / 右 | ツールバーの位置と共用 |
| Isometric | 等角 | |
| Orthographic | 正投影 | |
| Field of View | 視野角 | |
| Display (mode) | 表示スタイル | |
| Shaded | シェーディング | |
| Wireframe | ワイヤフレーム | |
| X-Ray | X線 | |
| Hidden Edges | 隠れたエッジ | |
| Grid | グリッド | |
| Section View (3D) | 断面ビュー | |
| Surface Analysis | サーフェス解析 | |
| Zebra Analysis | ゼブラ解析 | |
| Curvature Map | 曲率マップ | |
| Accuracy Report | 精度レポート | |
| Deviation Preview | 偏差プレビュー | |
| Reference (accuracy) | 参照 | |
| Model | モデル | |
| Depth of Field | 被写界深度 | |
| Tessellation | テッセレーション | |

## 図面(JIS 製図の用語)

| English | 日本語 | 備考 |
|---|---|---|
| Drawing | 図面 | |
| Sheet | シート | |
| Title Block | 表題欄 | |
| Standard | 規格 | |
| Projection | 投影法 | |
| First angle / Third angle | 第一角法 / 第三角法 | |
| Section View (drawing) | 断面図 | |
| Detail View | 詳細図 | |
| Hidden Lines | 隠れ線 | |
| Centreline | 中心線 | |
| Centre Marks | 中心マーク | |
| Bolt Circle | ピッチ円 | |
| Leader | 引出線 | |
| Note | 注記 | |
| Overall Dimensions | 外形寸法 | |
| Precision | 精度 | |
| Prefix / Suffix | 接頭辞 / 接尾辞 | |
| Limits / Basic (tolerance) | 限界 / 基準 | |
| SCALE | 尺度 | 表題欄の印字 |
| SHEET | シート | 表題欄の印字 |
| DATE | 日付 | 表題欄の印字 |
| PROJECTION | 投影法 | 表題欄の印字 |
| COMPANY / Company | 会社名 | |
| PART NO. / Part Number | 部品番号 | |
| REV / Revision | 改訂 | |
| MATERIAL | 材質 | 表題欄の印字 |
| DRAWN BY / Drawn By | 製図 / 製図者 | |
| CHECKED BY / Checked By | 検図 / 検図者 | |
| SECTION A-A | 断面 A-A | |
| DETAIL A | 詳細 A | |
