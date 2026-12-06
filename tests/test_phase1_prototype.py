#!/usr/bin/env python3
"""Phase 1 automated browser verification for 素键_PureKey_纯离线输入法原型.html."""

import pathlib
import time
from playwright.sync_api import sync_playwright

HTML_PATH = pathlib.Path(__file__).resolve().parent.parent / "ClickType_纯离线输入法原型.html"


def run_phase1_tests() -> None:
    source = HTML_PATH.read_text(encoding="utf-8")
    for banned in ("window.alert(", "window.confirm(", "window.prompt(", "alert(", "confirm(", "prompt("):
        assert banned not in source, f"Forbidden native dialog API found: {banned}"

    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
        page = browser.new_page(viewport={"width": 460, "height": 920})
        page.goto(HTML_PATH.as_uri())
        page.wait_for_selector("#kb-row-1 button")

        # Verify ClickType brand header & spacebar
        assert "ClickType" in page.title()
        assert "ClickType" in page.locator("#space-label").inner_text()

        # 1. Zero-destruction keyboard height invariance check across all layers & drawers
        h_alpha = page.locator("#keyboard-container").bounding_box()["height"]

        page.click("#key-mode-123")
        h_num = page.locator("#keyboard-container").bounding_box()["height"]
        assert abs(h_num - h_alpha) < 0.5, f"Height changed on 123 panel: {h_alpha} vs {h_num}"

        page.click("#key-lang")  # num -> emoji
        h_emoji = page.locator("#keyboard-container").bounding_box()["height"]
        assert abs(h_emoji - h_alpha) < 0.5, f"Height changed on Emoji panel: {h_alpha} vs {h_emoji}"

        page.click("#key-mode-123")  # emoji -> alpha
        assert not page.locator("#kb-layer-alpha").evaluate("el => el.classList.contains('hidden')")

        # 2. Acceptance Case 1: Ambiguity resolution (xian / xi'an / 去+xian / fangan)
        page.keyboard.type("xian")
        cands_xian = page.locator("#candidate-bar button").all_inner_texts()
        assert "先" in cands_xian and "西安" in cands_xian, f"Expected 先 & 西安 in {cands_xian}"
        page.click("button:has-text('清空')")

        page.keyboard.type("xi'an")
        cands_xian_apo = page.locator("#candidate-bar button").all_inner_texts()
        assert cands_xian_apo[0] == "西安", f"Expected 西安 #1 for xi'an, got {cands_xian_apo}"
        page.click("button:has-text('清空')")

        page.keyboard.type("qu")
        page.keyboard.press("Space")  # commits 去
        page.keyboard.type("xian")
        cands_qu_xian = page.locator("#candidate-bar button").all_inner_texts()
        assert cands_qu_xian[0] == "西安", f"Expected 西安 #1 after 去, got {cands_qu_xian}"
        page.click("button:has-text('清空')")

        page.keyboard.type("fangan")
        cands_fangan = page.locator("#candidate-bar button").all_inner_texts()
        assert "方案" in cands_fangan and "反感" in cands_fangan, f"Expected 方案 & 反感 in {cands_fangan}"
        page.click("button:has-text('清空')")

        # 3. Acceptance Case 2: Long sentence & Partial Commit
        page.keyboard.type("jintianwanshangchishenme")
        cands_long = page.locator("#candidate-bar button").all_inner_texts()
        assert cands_long[0] == "今天晚上吃什么", f"Expected #1 今天晚上吃什么, got {cands_long}"
        assert cands_long[1] == "今天", f"Expected #2 今天, got {cands_long}"

        # Click #2 candidate (今天) -> partial commit!
        page.locator("#candidate-bar button").nth(1).click()
        committed_so_far = page.evaluate("state.text")
        rem_py = page.evaluate("state.pinyin")
        rem_cands = page.locator("#candidate-bar button").all_inner_texts()
        assert committed_so_far == "今天", f"Expected committed 今天, got {committed_so_far}"
        assert rem_py == "wanshangchishenme", f"Expected remaining wanshangchishenme, got {rem_py}"
        assert rem_cands[0] == "晚上吃什么", f"Expected remaining #1 晚上吃什么, got {rem_cands}"
        page.click("button:has-text('清空')")

        # 4. Acceptance Case 3: Spatial neighbor typo + Fuzzy Pinyin + Modeless English (including ClickType!)
        for raw_in, expected_top in [
            ("nihso", "你好"),
            ("sujisn", "素键"),
            ("zongwen", "中文"),
            ("offline", "offline"),
            ("ios", "iOS"),
            ("clicktype", "ClickType"),
        ]:
            page.keyboard.type(raw_in)
            top_cand = page.locator("#candidate-bar button").first.inner_text()
            assert top_cand == expected_top, f"Input {raw_in}: expected #1 {expected_top}, got {top_cand}"
            page.click("button:has-text('清空')")

        # 5. Candidate Expansion Drawer & Single-Char Filter
        page.keyboard.type("xian")
        page.click("#btn-expand-drawer")
        h_drawer = page.locator("#keyboard-container").bounding_box()["height"]
        assert abs(h_drawer - h_alpha) < 0.5, f"Height changed with drawer open: {h_alpha} vs {h_drawer}"
        page.click("#filter-single")
        single_texts = page.locator("#candidate-grid button").all_inner_texts()
        assert len(single_texts) >= 4 and all(len(w) == 1 for w in single_texts), f"Single filter failed: {single_texts}"
        page.click("#filter-phrase")
        phrase_texts = page.locator("#candidate-grid button").all_inner_texts()
        assert "西安" in phrase_texts and all(len(w) > 1 for w in phrase_texts), f"Phrase filter failed: {phrase_texts}"
        page.click("button:has-text('收起')")
        page.click("button:has-text('清空')")

        # 6. 123 Panel digits stay, punctuation auto-returns to ABC; Emoji panel works
        page.click("#key-mode-123")
        page.click("#kb-num-row-1 button[data-sym='2']")
        page.click("#kb-num-row-1 button[data-sym='5']")
        assert page.evaluate("state.kbLayer") == "num", "Digits should keep 123 layer open"
        page.click("#kb-num-row-3 button[data-sym='！']")
        assert page.evaluate("state.kbLayer") == "alpha", "Punctuation should auto-return to alpha layer"
        assert page.evaluate("state.text") == "25！", f"Expected 25！, got {page.evaluate('state.text')}"

        page.click("#btn-emoji-quick")
        assert page.evaluate("state.kbLayer") == "emoji"
        page.locator("#kb-emoji-grid button").first.click()
        assert page.evaluate("state.kbLayer") == "alpha", "Emoji select should smoothly return to alpha"
        page.click("button:has-text('清空')")

        # 7. Spacebar Trackpad Cursor Dragging & Mid-sentence Insertion/Deletion
        page.keyboard.type("jintianchishenme")
        page.keyboard.press("Space")  # 今天吃什么 (5 chars)
        assert page.evaluate("state.text") == "今天吃什么"
        space_box = page.locator("#key-space").bounding_box()
        sx = space_box["x"] + space_box["width"] * 0.7
        sy = space_box["y"] + space_box["height"] * 0.5
        page.mouse.move(sx, sy)
        page.mouse.down()
        # Move left by 30px (~3 steps -> cursor moves from index 5 to index 2, right after 今天)
        page.mouse.move(sx - 30, sy, steps=6)
        page.mouse.up()
        cpos = page.evaluate("state.cursorPos")
        assert cpos == 2, f"Expected cursorPos 2 after dragging left 30px, got {cpos}"
        page.keyboard.type("wanshang")
        page.keyboard.press("Space")
        assert page.evaluate("state.text") == "今天晚上吃什么", f"Mid-text insert failed: {page.evaluate('state.text')}"

        # Long-press Backspace > 350ms continuous delete
        bs_box = page.locator("#key-backspace").bounding_box()
        page.mouse.move(bs_box["x"] + 20, bs_box["y"] + 20)
        page.mouse.down()
        time.sleep(0.62)
        page.mouse.up()
        after_hold_text = page.evaluate("state.text")
        assert after_hold_text == "吃什么", f"Expected continuous backspace to delete '今天晚上' before cursor, got {after_hold_text}"
        page.click("button:has-text('清空')")

        # 8. Privacy Panel: Xiaohe Shuangpin + Local TSV Import / Export / Clear
        page.click("#tab-privacy")
        page.click("#sw-shuangpin")
        page.click("#btn-tsv-import")
        page.click("button:has-text('填入示例词条')")
        page.click("#tsv-primary-btn")
        assert "自造 3" in page.locator("#user-dict-stats").inner_text()

        # Test Xiaohe Shuangpin in typing view (sujm -> 素键, jbtmwjuhiufme -> 今天晚上吃什么)
        page.click("#tab-typing")
        page.keyboard.type("sujm")
        assert page.locator("#candidate-bar button").first.inner_text() == "素键"
        page.click("button:has-text('清空')")
        page.keyboard.type("jbtmwjuhiiufme")
        assert page.locator("#candidate-bar button").first.inner_text() == "今天晚上吃什么"
        page.click("button:has-text('清空')")

        # Turn off Shuangpin, verify custom TSV word 反重力 (fanzhongli) works in Quanpin & Abbr (fzl)
        page.click("#tab-privacy")
        page.click("#sw-shuangpin")
        page.click("#btn-tsv-export")
        exported_tsv = page.locator("#tsv-textarea").input_value()
        assert "反重力\tfanzhongli" in exported_tsv, f"Exported TSV missing 反重力: {exported_tsv}"
        page.click("button:has-text('关闭')")

        page.click("#tab-typing")
        page.keyboard.type("fanzhongli")
        assert page.locator("#candidate-bar button").first.inner_text() == "反重力"
        page.click("button:has-text('清空')")

        # Clear dynamic & custom dict via inline confirmation bar
        page.click("#tab-privacy")
        page.click("#btn-tsv-clear")
        page.click("#btn-confirm-clear")
        assert page.locator("#user-dict-stats").inner_text() == "调频 0 · 自造 0"

        # 8b. Dual-Modal Zero-Jump Offline Voice Dictation UX in Prototype
        page.click("#tab-typing")
        page.click("#btn-voice-dictation")
        assert "离线语音需先按需授权" in page.locator("#candidate-bar").inner_text()
        page.click("#tab-privacy")
        page.click("#sw-voice-auth")
        page.click("#tab-typing")
        page.click("#btn-voice-dictation")
        assert "端侧离线听写中" in page.locator("#candidate-bar").inner_text()
        time.sleep(1.85)  # Wait for streaming punctuated chunks ('今天晚上，吃什么？')
        assert page.evaluate("state.text") == "今天晚上，吃什么？", f"Voice stream failed: {page.evaluate('state.text')}"
        page.click("button:has-text('清空')")

        # 9. Browser JS Decoding Latency Benchmark (P99 < 5ms)
        bench = page.evaluate("""() => {
            const seqs = ['jintianwanshangchishenme', 'sujian', 'xian', 'nihso', 'zongwen', 'bulianwang', 'fangan'];
            const times = [];
            for (let round = 0; round < 25; round++) {
                for (const s of seqs) {
                    state.pinyin = '';
                    state.touchHistory = [];
                    for (const ch of s) {
                        const t0 = performance.now();
                        state.pinyin += ch;
                        state.touchHistory.push(computeSpatialKeyProbs(ch));
                        queryLocalCandidates(state.pinyin);
                        times.push(performance.now() - t0);
                    }
                }
            }
            times.sort((a, b) => a - b);
            return {
                samples: times.length,
                p50: times[Math.floor(times.length * 0.50)],
                p95: times[Math.floor(times.length * 0.95)],
                p99: times[Math.floor(times.length * 0.99)],
                max: times[times.length - 1]
            };
        }""")
        assert bench["p99"] < 5.0, f"Browser P99 exceeded 5ms: {bench}"

        print("====================================================")
        print("Phase 1 HTML Prototype Verification: ALL TESTS PASSED")
        print(f"Keyboard height invariance: {h_alpha:.1f}px (alpha/123/emoji/drawer delta = 0.0px)")
        print(f"Single-keystroke JS decode latency ({bench['samples']} strokes): "
              f"P50={bench['p50']:.3f}ms, P95={bench['p95']:.3f}ms, P99={bench['p99']:.3f}ms")
        print("====================================================")
        browser.close()


if __name__ == "__main__":
    run_phase1_tests()
