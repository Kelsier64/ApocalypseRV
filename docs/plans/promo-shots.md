# 宣傳鏡頭

用[錄影工具](../guides/playgrounds.md#promotional-shots)一次錄一顆鏡頭，剪接由使用者用剪輯軟體做。可以誇張，不必完全照遊戲規則，但只在錄影場景裡作弊。

正式版是 1080p、60 格，有遊戲音效，沒有介面和字幕。直式版另外構圖重錄。RV 最後被炸毀的結局和 `original` 的線索不放進宣傳。

## 已有試拍，待使用者看過

- **抱著屍體躲導彈**（`strike-run`）：四個機位，正面、側面遠景、第一人稱、啞彈。
- **空拍中繼站**（`station-tour`）：十個種子，五種輪廓各兩座，其中三座是破樓。

畫面風格與運鏡確認後，才拍下面五顆。

## 尚未拍

| 鏡頭 | 內容 | 可借用 |
|---|---|---|
| 霧裡的巨人（10 秒） | RV 停在森林路邊，車燈照進霧裡，旋律由遠而近。一棵「樹」抬起來，鏡頭上搖，三顆喇叭轉過來。霧要濃到分不出腿和樹 | [giant_tree_chase_playground.gd](../../tests/playgrounds/giant_tree_chase_playground.gd)、[slender_speaker_playground.gd](../../tests/playgrounds/slender_speaker_playground.gd) |
| 燈塔巨人掃光（10 秒） | 無霧的夜晚，光束掃過樹林，RV 關燈。光掃過去，停住，再慢慢轉回來，畫面變白。光束可以加長 | [lighthouse_giant_playground.gd](../../tests/playgrounds/lighthouse_giant_playground.gd) |
| 點亮中繼站（12 秒） | 全黑，只有信標在閃。裝上電池，小螢幕一排排亮，只剩一個有心跳。接著切走廊，最後切屋頂紅燈。室內是另一個世界，室內外分開拍 | [dispatch_network_playground.gd](../../tests/playgrounds/dispatch_network_playground.gd) |
| 地形（15 秒） | 沿公路低飛過六種地形和一條河，最後固定鏡頭，從白天快轉到夜晚 | [terrain_playground.gd](../../tests/playgrounds/terrain_playground.gd) 的 `pose_for` |
| 走去中繼站（15 秒） | 車燈照著斷路；背後遠景，霧裡三顆紅燈；第一人稱翻過土丘，整面牆浮出來。選有電線桿和鐵絲網的站 | [megashelter_world_playground.gd](../../tests/playgrounds/megashelter_world_playground.gd) 的 `WALKS` |
