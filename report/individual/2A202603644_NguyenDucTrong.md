# Báo cáo cá nhân · Day26 Release gate — NguyenDucTrong-2A202603644

> Mọi số liệu dưới đây lấy từ report do CLI sinh ra với `student_id: 2A202603644` (mock LLM deterministic, chạy lại ra cùng kết quả). Trace id dẫn trong báo cáo khớp với trường `trace_id` của report JSON tương ứng.

## 1. Thông tin

- Họ tên: Nguyễn Đức Trọng
- MSSV (trùng `student.yaml`): 2A202603644
- Email: 26ai.trongnd4@vinuni.edu.vn
- Link repository: https://github.com/fishiousrend05/K5-Track2-DAY26-NguyenDucTrong-2A202603644-LLMOps-AgentOps-Release-Observability
- Dataset version (in ra khi chạy `eval`): `ds-26991b4d96` (main, 20 ticket) · `ds-6fb9420f53` (peak, 20 ticket)
- Hệ điều hành / Python: Windows 11 / Python 3.11.9

## 2. CP1 — Trace agent ADK

- Example 1 (span tool `say_hello`): trace id `466748f0fc3a4d6b9b8d09fdf39e032c` — ảnh `submission/evidence/cp1-example1-tool.png`
- Example 2 `hello-agent-request` (tag `google-adk`, `cookbook`; metadata `example = named-trace`): trace id `5552336433c0d76bf7f75dd0e2a1fb23` — ảnh `submission/evidence/cp1-example2-named.png`
- Example 3 `research-pipeline` (span `researcher`, `writer` + token): trace id `296e3c94a92faceeffbcdb6bd405156e` — ảnh `submission/evidence/cp1-example3-pipeline.png`
- Example 4 `adk-request` + score `user-feedback = 1` (NUMERIC, "The answer was helpful."): trace id `6ad87dff56dc35419bc229384544e336` — ảnh `submission/evidence/cp1-example4-score.png`
- **Vì sao Example 2 phải dùng `run_async()`:** `propagate_attributes(...)` gắn trace name/tags/metadata vào *OpenTelemetry context hiện tại* (contextvars). `runner.run()` là wrapper đồng bộ: nó chạy vòng lặp agent trong một thread/event loop riêng, nên context của khối `with` không được truyền sang, và các span ADK sinh ra không mang attributes. Trace Example 1 vì thế chỉ có tên mặc định, không tag. `run_async()` chạy ngay trong coroutine hiện tại, context được giữ nguyên, nên mọi span con (agent → LLM → tool) đều mang `hello-agent-request` + tag + metadata. Trên Langfuse, trace `5552336433c0d76bf7f75dd0e2a1fb23` (Example 2) có metadata `example = named-trace` + tag, còn trace `466748f0fc3a4d6b9b8d09fdf39e032c` (Example 1, chạy bằng `run()`) thì không.

## 3. CP2 — Release unit và baseline

- Digest của v1: `sha256:417e8368e80dc27a`
- **Trường trong digest:** `model`, `params`, `prompt`, `tools` (`PINNED_FIELDS`). Đây là những thứ quyết định hành vi: đổi bất kỳ trường nào thì output thay đổi, nên phải ra digest mới. **Không nằm trong digest:** `name`, `description`, `commit_message`. Đây chỉ là mô tả, sửa chính tả commit message không được tạo ra "bản phát hành mới". Digest được tính trên JSON chuẩn hóa (`sort_keys=True`, kể cả key lồng nhau), nên thứ tự key trong YAML không ảnh hưởng.
- **Metric baseline v1** (`submission/reports/eval-v1-417e8368.json`):

| score | category | priority | escalate | json_valid | tool_error | p95 | cost/item |
|---|---|---|---|---|---|---|---|
| 68.3% | 85.0% | **50.0%** | 70.0% | 100% | 0% | 1074 ms | $0.000064 |

- **Field yếu nhất: `priority` (50%)**, tiếp theo là `escalate` (70%). Nguyên nhân: prompt v1 chỉ nói "priority là P1, P2 hoặc P3", không có luật khi nào là P1/P2/P3, và không có luật escalate. Hai trace minh họa (lọc version `v1-417e8368` trên Langfuse, ảnh `submission/evidence/cp2-filter-version.png`; ảnh trace `cp2-trace-T021.png`, `cp2-trace-T019.png`):
  - **T021** ("hộp bị móp, sản phẩm vỡ, giá trị 11.500.000 đồng"), trace `c65d636292474d29a27021488b4d0bd2`: gold `hang_hong / P1 / escalate=true`, output `priority: P3`. Sự cố nghiêm trọng nhất bị xếp mức thấp nhất, vì prompt v1 không có luật "hàng vỡ là P1".
  - **T019** ("màn hình bị ướt và hỏng mạch, cần xử lý gấp"), trace `2a87cbb1b86835b6fa1945795cb01d99`: gold `hang_hong / P1 / escalate=true`, output `P2 / escalate=false`. Sai cả priority lẫn escalate, vì v1 không có luật escalate.
  - Tổng cộng 10/20 ticket sai priority, sai theo cả hai chiều: P1 bị hạ xuống (T003, T007, T019, T021), P3 bị nâng lên (T050, T051 thành **P1**, T055). Như vậy model đang gần như đoán ngẫu nhiên vì thiếu tiêu chí.
- **Sửa `v1.yaml` sau khi đăng ký:** đổi `temperature: 0.2 → 0.3` rồi chạy `eval --label production`, CLI dừng với exit 1:
  `File release/bundles/v1.yaml đã bị sửa sau khi đăng ký: digest sha256:f749318531a3be89 khác sha256:417e8368e80dc27a trong registry. Version là bất biến — hoàn tác thay đổi và tạo bundle mới.`
  Đã hoàn tác. Như vậy là đúng: nếu sửa tại chỗ thì "v1" không còn là thứ đã được eval/duyệt, rollback về v1 sẽ khôi phục một cấu hình chưa từng được kiểm, và trace cũ gắn nhãn v1 trở nên sai. Version bất biến; chỉ nhãn `production` được dời.

## 4. CP3 — Eval gate

- **Lần INCONCLUSIVE** (log: `submission/evidence/cp3-gate-inconclusive.log`):
  `eval --bundle release/bundles/v1.yaml --limit 10` rồi `gate --baseline eval-v1-417e8368.json --candidate v1-limit10.json` → **INCONCLUSIVE** (exit 2), lý do `candidate: n=10 < min_samples=15`. Cùng một bundle với baseline mà vẫn không PASS, vì 10 ticket chưa đủ bằng chứng.
- **Lần thử với `scratch/v1-temp.yaml`** (v1 với temperature 0.8; log `submission/evidence/cp3-gate-temp.log`) → **FAIL** (exit 1):

| check | giá trị | ngưỡng | kết quả |
|---|---|---|---|
| json_valid_rate | 1.0000 | ≥ 0.95 | OK |
| tool_error_rate | 0.0000 | ≤ 0.05 | OK |
| score_drop | **0.0333** | ≤ 0.02 | **X** |
| p95_latency_ratio | 1.0086 | ≤ 1.3 | OK |
| cost_ratio | 1.0000 | ≤ 2.0 | OK |

  Score 68.3% → 65.0% (category 85 → 80%, priority 50 → 45%). Mock cộng phạt `max(0, T − 0.3) × 0.2` vào xác suất trả lời đúng, nên temperature 0.8 giảm độ chính xác khoảng 10 điểm % mỗi field. JSON vẫn hợp lệ 100% vì chỉ hỏng JSON khi T > 1.0.
- **INCONCLUSIVE khác FAIL:** FAIL là đủ bằng chứng và bằng chứng nói bản này tệ hơn. INCONCLUSIVE là chưa đủ bằng chứng để kết luận (ít mẫu, judge chưa chấm đủ, thiếu metric). Coi INCONCLUSIVE là PASS nghĩa là "không đo được thì cho qua". Khi đó cách dễ nhất để lọt gate là chạy eval nhỏ hoặc để judge timeout. Gate phải mặc định an toàn: chưa chứng minh được thì dừng lại (`paused`) chờ thêm bằng chứng, không promote.
- **Vì sao `score_drop` so với baseline:** ngưỡng tuyệt đối (ví dụ score ≥ 60%) không bắt được regression "tụt vài điểm nhưng vẫn trên ngưỡng". Bản temperature 0.8 vẫn có score 65% > 60% và JSON 100%, nhưng tệ hơn production 3.3 điểm. Baseline là thứ đang chạy thật, nên câu hỏi đúng là "candidate có tệ hơn cái đang có không".

## 5. CP4 — Candidate và phát hành

- **Sửa gì trong `v2.yaml`** (chỉ sửa `prompt`, giữ model `logix-mini`, temperature 0.2, tool schema):
  1. Thêm luật priority rút ra từ dữ liệu: `P1` hàng hỏng/vỡ/ướt hoặc trễ ≥ 5 ngày; `P2` trễ < 5 ngày, sai địa chỉ, hoàn tiền; `P3` câu hỏi chung. Nhắm vào priority 50%.
  2. Thêm luật escalate: `escalate = true khi ticket là P1`; hạng VIP/doanh nghiệp không làm đổi priority. Nhắm vào escalate 70%.
  3. Thêm 1 ví dụ JSON (hàng vỡ → `hang_hong/P1/true`).
  Đã thử bản chỉ có luật (không ví dụ): score 85.0%, priority 75%. Thêm ví dụ thì lên 88.3%, priority 80%, category 90%. Chọn bản có ví dụ.
- **Metric v1 → v2:**

| Metric | v1 | v2 |
|---|---|---|
| score | 68.3% | **88.3%** (+20.0) |
| category / priority / escalate | 85.0% / 50.0% / 70.0% | 90.0% / **80.0%** / **95.0%** |
| json_valid / tool_error | 100% / 0% | 100% / 0% |
| p95 latency | 1074 ms | 1131 ms (×1.053) |
| cost / item | $0.000064 | $0.000085 (×1.328) |

- **Đánh đổi:** prompt dài hơn nên token input tăng. Cost tăng ×1.33 (policy cho tối đa ×2.0, còn dư địa ~0.67) và p95 tăng ×1.05 (tối đa ×1.3). Đổi lấy +20 điểm score. Không chọn `logix-pro`: theo bảng giá mock, input đắt gấp ~17 lần, chắc chắn vượt `cost_ratio_max`.
- **Release `paused`** (`--judge-timeout 0.3`): release `rel-32bf734aad`, gate INCONCLUSIVE vì judge chỉ chấm 12/20 ticket (`judge_coverage=0.6 < 0.9`) ở cả baseline lẫn candidate, production giữ v1. Đáng chú ý: trên 12 ticket đã chấm, candidate có score 88.9% so với 69.4% của baseline, "trông như" tốt hơn hẳn, nhưng gate vẫn không cho qua vì 8 ticket chưa chấm có thể chứa đúng các ca lỗi. **Release `promoted`**: release `rel-51f1cc9055`, gate PASS (5/5 check OK), production → v2 `sha256:eef49355ad102286`. Evidence: `submission/reports/rel-51f1cc9055-{baseline,candidate,gate}.json`; audit có 2 dòng `paused` → `promoted`.
- PR v2 có check `eval-gate` xanh: https://github.com/fishiousrend05/K5-Track2-DAY26-NguyenDucTrong-2A202603644-LLMOps-AgentOps-Release-Observability/pull/2. v2 được merge vào `main` bằng fast-forward trước khi kịp tạo PR, nên PR được dựng lại trên đúng trạng thái trước merge: base `cp4-base` (commit `5aad563`, production v1, chưa có v2) ← head `cp4-v2-pr` (commit `a50ad93`, chỉ thêm `v2.yaml`). CI so v1 với v2 như PR gốc: ✅ `eval-gate / gate (pull_request)` thành công trong 6s. Ảnh `submission/evidence/cp4-pr-green.png`.
- **So trace v1 và v2 trên cùng ticket** (release `rel-51f1cc9055`):
  - **T021** (hàng vỡ, gold P1): v1 (`v1-417e8368`) trace `0bc0a7acb96e02d2c0c220cc107be40d` trả **P3**; v2 (`cand-eef49355`) trace `2a0284781ff8ebc25aecaa6b732bc20f` trả **P1**, đúng cả 3 field (`field_accuracy` 0.67 → 1.00; token 246 → 389 do prompt dài hơn). Luật "P1: hàng bị hỏng/vỡ/ướt" có tác dụng. Ảnh: `submission/evidence/cp4-trace-compare-v1.png`, `cp4-trace-compare-v2.png`.
  - Chưa sửa hết: T019 vẫn ra P2 ở v2 (trace `a56648a5be3909fcc13a9ff68c112f40`; escalate đã đúng), và T051 vẫn ra P1. Priority 80% vẫn là field yếu nhất của v2, là ứng viên cho v3 (thêm ví dụ P3 hoặc few-shot cho câu hỏi tài khoản).

## 6. CP5 — Báo cáo sự cố hotfix

- **Timeline** (giờ GMT+7):

| Giờ | Sự kiện | Release id |
|---|---|---|
| 16:26 | `make-fault` sinh `v3-hotfix.yaml` từ production v2, commit message: "Câu trả lời tự nhiên, bớt máy móc cho đội CSKH" | — |
| ~16:30 | PR #1 thêm v3-hotfix (https://github.com/fishiousrend05/K5-Track2-DAY26-NguyenDucTrong-2A202603644-LLMOps-AgentOps-Release-Observability/pull/1): check `eval-gate` **đỏ** (sau khi bật Actions và reopen), không merge | — |
| 16:35:44 | `release` → **BLOCKED** (score_drop 0.1667 > 0.02), production giữ v2 | `rel-54f28f72fa` |
| 16:35:50 | Sales ép lên: override `emergency-promotion-v1`, ticket `INC-2603`, kết quả **OVERRIDE-PROMOTED**, production = v3 | `rel-7fbd50a703` |
| ~16:35:53 | `eval --label production` (version `v3-6531d40c`): score 71.7%, regression thấy trên Langfuse | — |
| 16:35:56 | `rollback --to-version 2`, production = v2 (6 giây sau khi override) | `rel-e13962fae7` |

- **Thay đổi trong hotfix** (`diff --a v2.yaml --b v3-hotfix.yaml`): chỉ một trường pinned là `params`, với `temperature: 0.2 → 1.0`. Prompt, model và tools giữ nguyên. Digest `sha256:eef49355ad102286 → sha256:6531d40c2737f713`.
- **Nguyên nhân gốc và chuỗi bằng chứng:**
  1. *Trường bị đổi:* temperature 1.0 (diff ở trên). Commit message nghe hợp lý ("tự nhiên hơn") nhưng temperature ảnh hưởng mọi field phân loại, không chỉ phần summary.
  2. *Biểu hiện trong trace* (lọc version `cand-6531d40c` trên Langfuse), so với v2 trên cùng ticket:
     - T014 (hoàn tiền): v2 `hoan_tien/P2/false` (đúng cả 3) → v3 phân loại thành `khac`, sai cả category, priority, escalate (`khac/P3/true`). Trace v3 `c008f6ff959bfa8734ab7b066a87ef5e` vs v2 `6b161b146b4c4f546c1bdf24eae039bf` (release `rel-54f28f72fa`); trên production sau override: `e93bd338dd4777c365b5a74a767cbf23`.
     - T050 (câu hỏi chung): v2 `khac/P3/false` (đúng) → v3 `khac/P2/false`, câu hỏi chung bị nâng lên P2. Trace v3 `5a12fc4486cd66aeceec983f92574d7e` vs v2 `96161516175315206fcc0603a23f7fb4`; trên production sau override: `adf619ecc6e5a7471f97a9bf3d21499a`.
     - T003 (trễ 5 ngày, gold P1): v2 P1 → v3 **P3** (trace `34afc6358dfcb475ed816f42c6651472`). T056: v3 đổi category `giao_tre` → `sai_dia_chi` (trace `875d5ecd956fcd05db235d477e3b6208`). Lỗi rải ngẫu nhiên trên mọi field, đúng dấu hiệu của temperature cao, chứ không phải lỗi một luật cụ thể.
  3. *Check gate hỏng:* score 88.3% → 71.7% (category 90 → 80%, priority 80 → 55%, escalate 95 → 80%), nên `score_drop = 0.1667` so với ngưỡng 0.02 (vượt ~8 lần). Bốn check còn lại đều OK: json_valid 100%, tool_error 0%, p95 ×1.008, cost ×1.0.
- **Nếu policy chỉ có ngưỡng tuyệt đối:** **không bắt được.** Hai check tuyệt đối của policy đều đạt (json_valid 100% ≥ 95%, tool_error 0% ≤ 5%), và latency/cost gần như không đổi. Thậm chí score của v3 (71.7%) còn cao hơn v1 (68.3%), bản từng chạy production. Một ngưỡng tuyệt đối kiểu "score ≥ 65%" cũng cho qua. Chỉ phép so với baseline (v2 88.3%) mới lộ ra mức tụt 16.7 điểm.
- **Override:** reason `"Sales yeu cau len trong toi nay, chap nhan rui ro va theo doi production"`, ticket `INC-2603` (release `rel-7fbd50a703`, audit ghi đủ `override` + `production_version_after: 3`). Kiểm soát override nên: (1) chỉ cho các đường có tên trong `allowed_overrides`, bắt buộc reason + ticket (code đã `raise ValueError` nếu thiếu, không ghi audit, không promote); (2) yêu cầu người duyệt thứ hai khác người đẩy hotfix (four-eyes); (3) override có thời hạn, tự rollback hoặc bắt buộc eval lại trong N giờ; (4) cảnh báo ngay khi có `override-promoted` trong audit, và review định kỳ số lần override.
- **Rollback:** `python src/run.py rollback --to-version 2 --reason "Regression score 88.3%→71.7% do temperature 1.0" --ticket INC-2603`, đo được **2.3 giây** tính cả khởi động Python (`submission/evidence/cp5-incident.log`); bản thân thao tác chỉ là ghi lại nhãn trong `registry.json`. Chỉ cần registry (version 2 còn nguyên digest và file bundle) và quyền dời nhãn. Nhanh hơn rollback code vì không revert commit, không build, không deploy, không chạy lại CI: version cũ bất biến và đã được eval, chỉ việc trỏ nhãn `production` về nó. Mọi trace sau đó mang version v2, nên thấy ngay regression hết.
- **Phòng ngừa:** (1) bảo vệ nhánh `main`: bắt buộc check `eval-gate` xanh mới merge được bundle; (2) với thay đổi `params` mang tính "tinh chỉnh", yêu cầu commit message nêu rõ metric kỳ vọng; (3) ràng buộc thêm theo từng field (ví dụ `priority_acc` không tụt quá 5 điểm), vì tổng score có thể che một field sập; (4) chặn phát hành ngoài giờ nếu không có on-call; (5) canary sticky (B1) trước khi 100%.
- PR hotfix có check `eval-gate` đỏ: https://github.com/fishiousrend05/K5-Track2-DAY26-NguyenDucTrong-2A202603644-LLMOps-AgentOps-Release-Observability/pull/1 (không merge). ❌ `eval-gate / gate (pull_request)` failing after 7s, "All checks have failed". Exit code 1 (FAIL) chặn merge. Ảnh `submission/evidence/cp5-pr-red.png`.

## 7. Bonus

- **B1 — Canary** (`src/lab/canary.py`, `tests/test_my_canary.py`): test `test_open_session_keeps_bundle_when_percent_increases` gán 300 session ở 5%, rồi tăng lên 25% và 50%, khẳng định không session nào đổi cohort. Nếu `assign` bốc thăm lại theo tỉ lệ hiện tại, các session có bucket 5..49 sẽ nhảy từ stable sang canary và test fail. `test_abort_drains_canary_and_routes_new_sessions_to_stable` kiểm tra abort trả về đúng danh sách canary (đã sắp xếp), session mới đi stable, session canary cũ giữ cohort cho tới khi `end_session`. **Vì sao hash ổn định theo session_id vẫn chưa đủ:** hash cho bucket cố định, nhưng quyết định là `bucket < percent`. Khi percent đổi, cùng bucket có thể cho kết quả khác, nên ticket nhiều lượt sẽ đổi bundle giữa hội thoại (ví dụ lượt 1 theo luật v2, lượt 2 theo luật v3). Phải lưu cohort lần đầu và tái sử dụng.
- **B2 — Drift:** `python src/run.py drift` → **PSI = 0.4919 → `drift`** (> 0.2). Lệch lớn nhất: `giao_tre` 35.0% → 57.5%, `hang_hong` 25.0% → 5.0%. Eval production v2 trên peak (`ds-6fb9420f53`): score 91.7% (cat 90%, pri 95%, esc 90%), json_valid **95%** (đúng sát ngưỡng 0.95), p95 1141 ms. Bundle không đổi nhưng metric đổi (score +3.4, escalate −5, json_valid −5), vì thành phần đầu vào khác: nhiều ticket giao trễ dễ phân loại, ít ticket hàng hỏng. Drift không nhất thiết làm metric xấu đi, nhưng làm số liệu trên dữ liệu thường không còn đại diện. **Cảnh báo đề xuất:** tính PSI trên cửa sổ trượt ≥ 200 ticket (20 ticket quá nhiễu); `watch` khi 0.1–0.2, chỉ page khi PSI > 0.2 liên tiếp 2 cửa sổ *và* có metric chất lượng (json_valid, score trên mẫu có nhãn) xấu đi. Như vậy mùa cao điểm có thể đoán trước sẽ không gây báo động giả.

## 8. Khó khăn và cách xử lý

- In tiếng Việt ra console Windows lỗi `UnicodeEncodeError: 'charmap' codec` khi tự viết script thử nghiệm: đặt `PYTHONIOENCODING=utf-8` (CLI của lab đã tự `reconfigure` stdout).
- Workflow ADK 2.x dùng `edges` dạng chain tuple `(START, researcher, writer)`: đọc `google/adk/workflow/utils/_graph_parser.py` để xác nhận.
- Thứ tự Git cho CP4/CP5: PR phải *thêm* bundle so với `main` thì CI mới chạy gate. Vì vậy mở PR v3-hotfix trước khi commit file v3 lên `main`.
- API đọc trace/score kiểu cũ của Langfuse Cloud (`GET /api/public/traces`, `/api/public/scores`) đã bị gỡ ngày 16/11/2026 (HTTP 410): chuyển sang `GET /api/public/v2/observations` và `/api/public/v3/scores` để kiểm tra trace bằng script.
- GitHub Actions không chạy workflow `eval-gate` cho PR #1 (tab Checks = 0). Nguyên nhân: repo là fork, GitHub tắt workflow mặc định ("Workflows aren't being run on this forked repository"). Cách xử lý: bấm "I understand my workflows, go ahead and enable them" trong tab Actions, rồi close/reopen PR #1 để kích hoạt lại; PR #2 tạo sau khi bật nên chạy ngay.

## 9. Tự đánh giá

- Điểm tự chấm: C1 10/10 · C2 15/15 · C3 25/25 · C4 20/20 · C5 20/20 · C6 10/10 · Bonus B1 5 + B2 5
- Điều học được nhiều nhất: một regression "nghe hợp lý" (temperature 1.0) vẫn qua mọi ngưỡng tuyệt đối, và score còn cao hơn bản production cũ. Chỉ có so với baseline, cộng với version bất biến và audit, mới bắt được và rollback trong vài giây.

## 10. Tài liệu tham khảo

- Slide Day26 (§1–§5); Langfuse Cookbook "Observability for Google ADK"; tài liệu Langfuse Python SDK v4 (`create_trace_id`, `create_score`, `propagate_attributes`).
- Công cụ AI: Claude Code, dùng để giải thích đề, gợi ý cài đặt `compute_digest` / `decide` / `decide_and_record` / canary / PSI, viết test bổ sung và nháp báo cáo. Mọi số liệu lấy từ report do CLI sinh với MSSV của tôi.
