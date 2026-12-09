# 平成（1997〜2005 ごろ）の Y2K デザインの美学：メモ

持ち主に「平成ゲームの Y2K デザインの美学を学習して」と言われて調べたことのまとめ。アプリの見た目を決めるときの手本にする。

## 時代と流れ
- Y2K（Y2K フューチャリズム）：だいたい 1997〜2004 年。テクノロジーへの楽観と「新しい千年紀」への期待。クローム、透明なプラスチック、つるっとした 3D、テクノ・クラブ音楽とつながる
- そのあと（2004〜2013 ごろ）の Frutiger Aero は、同じ流れをもっと洗練・企業向けにしたもの：半透明の面、やわらかいグラデーション、丸い角、金属のハイライト、空・水・泡
- 日本では「スケルトン」（透明・半透明の筐体）が 1990 年代後半〜2000 年代はじめに流行：NINTENDO 64・ゲームボーイの透明版、ドコモの mova など。中身を見せて、むずかしい技術をポップで身近にした

## 美学の決まり（読み取れたこと）
1. **素材が主役**：透明・半透明のプラスチック（中の部品が透けて見える）、パールホワイト、アイスブルー、銀・クローム。つやは「するどい白いハイライトの帯」と、なめらかなグラデーションで出す
2. **色は少なく、1 色だけ強く**：銀・白・アイスブルーなどの地に、ホットピンク・ライム・オレンジのどれか 1 色。透明な色（クリアパープル、クリアブルー）
3. **形は丸く、下には格子**：カプセル型のボタン、泡、円・軌道の輪。でも置き方はきっちりした格子（WipEout の The Designers Republic：スイス風の格子＋カタカナ・漢字＋テクノ）
4. **文字は 2 種類だけ**：横に広い幾何学的な書体（テクノ感）と、画面（液晶）の中のドット・液晶の文字。英字のラベルは小さく大文字で間をあける。カタカナ・漢字を「模様」として添える
5. **情報を飾りにする**：型番・シリアル番号・座標・バーコード・注意書きのような小さな文字を、すみに飾りとして置く（中身は飾らない）
6. **光**：グロー、レンズフレア、ハイライト。選んでいるものはふわっと光る
7. **動き**：メニューの中で物がゆっくり浮かぶ・回る（ゲームキューブの立方体、PS2 の 3D の模型、ドリームキャストの水と雲）。切り替えは拡大と光で。音は短い電子音
8. **一画面にひとつの主役**：飾りは端に、まんなか（写真や中身）はすっきり。全部を飾ると安っぽくなる（このアプリで、全部の文字をドットにしたら「チープ」「美学がない」と言われた）

## このアプリでの使い方（案）
- 本体：パールホワイト＋するどいハイライトの帯。大事なパネルだけ半透明のスケルトン（すりガラスに格子が透ける）
- 差し色：オレンジ 1 色（今のまま）
- 文字：ふだんは SF の横に広い字幅（`Font.system(...).width(.expanded)`）で英字のラベル、本文はふつうの書体。液晶の中だけドット（DotGothic16）
- 飾り：すみに小さな型番や「SHARED ALBUM SYSTEM」などのラベル、軌道の輪
- 液晶の画面：バックライト・ドット・ガラスの反射（`.lcdScreen()`、済み）
- 動き：選んだものがふわっと光る、アルバムの表紙がゆっくり浮かぶ

## 出典
- [Frutiger Aero（Wikipedia）](https://en.wikipedia.org/wiki/Frutiger_Aero)
- [Y2K Futurism（Aesthetics Wiki）](https://aesthetics.fandom.com/wiki/Y2K_Futurism)
- [Y2K（daisyUI のデザインの傾向）](https://trends.daisyui.com/trend/y2k/)
- [What is Frutiger Aero（Dazed）](https://dazeddigital.com/life-culture/article/58103/1/what-is-frutiger-aero-aesthetic-tiktok-msn-messenger-windows-vista-noughties)
- [Bring back the cool save file screens（PS2・ゲームキューブ・ドリームキャストの保存画面）](https://digitechbytes.com/digital-lifestyle-productivity/bring-back-the-cool-save-file-screens/)
- [The PS2's Foreboding Aesthetic](https://scanlines.substack.com/p/the-ps2s-foreboding-aesthetic)
- [WipEout の The Designers Republic（Creative Bloq）](https://www.creativebloq.com/news/wipeout-design-inspiration)
- [WipEout had some of gaming's coolest branding（Kotaku）](https://kotaku.com/wipeout-had-some-of-gamings-coolest-branding-1783707474)
- [平成の“透明なゲームボーイ”を覚えてる？「スケルトンデザイン」が今また流行している理由（現代ビジネス）](https://gendai.media/articles/-/156430)
