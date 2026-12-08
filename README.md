# EGO1 24 小時制數位時鐘（純 XUP_LIB Block Design）使用與驗收說明

## 檔案清單（`D:\我的下載\ego1_clock\`）

- `build_ego1_clock.tcl`：Vivado 2019.1 一鍵建置 Tcl 腳本（建立專案、匯入 `XUP_LIB`、自動搭建純邏輯閘 Block Design、匯入未修改之 `lab0.xdc` 並產出 `.bit` 燒錄檔）。
- `lab0.xdc`：老師提供之 EGO1 原版腳位約束檔（完全未修改）。

---

## 在 Vivado 2019.1 執行 Tcl 腳本步驟

1. 開啟 **Vivado 2019.1**。
2. 執行腳本（兩種方式擇一）：
   - **方法 A（最簡單）**：點選 Vivado 上方選單 **Tools → Run Tcl Script...**，直接選取 `D:\我的下載\ego1_clock\build_ego1_clock.tcl`。
   - **方法 B（Tcl Console）**：在視窗最下方的 **Tcl Console** 輸入以下指令並按 Enter：
     ```tcl
     source "D:/我的下載/ego1_clock/build_ego1_clock.tcl"
     ```
   > **提示**：腳本預設會把 Vivado 專案建在純英文路徑 `D:/vivado_projects/ego1_clock`（避免 Vivado 2019.1 中文路徑相容性問題），並自動跑完合成、佈局繞線與產生 Bitstream（約 1～2 分鐘）。
   > 若只想先產生 Block Design 觀看電路圖、暫不跑合成，可先在 Tcl Console 輸入 `set run_bitstream 0` 再執行 `source`。
3. 執行完成後，點選左側 Flow Navigator → **IP INTEGRATOR → Open Block Design**，即可看到三個清晰的階層方塊：
   - `clk_and_ctrl`：4 顆 `xup_clk_divider`（1 Hz / 60 Hz / 1 kHz / 50 Hz）、上升沿脈衝產生器、按鍵除彈跳與暫停／加速選擇閘。
   - `time_counter`：同步 Mod-10 / Mod-6 秒分計數器與 24 小時制（`00~23`）計數器。
   - `display_driver`：2-bit 掃描計數器、2-to-4 位選解碼器、雙 4-to-1 多工器與純邏輯閘 BCD 轉七段解碼器（含 `-` 分隔線）。

---

## 燒錄到 EGO1 開發板

1. 將 EGO1 以 USB 線連接電腦並打開電源開關。
2. 在 Vivado 左側點選 **PROGRAM AND DEBUG → Open Hardware Manager → Open Target → Auto Connect**。
3. 點選 **Program Device**，選擇產出的 Bitstream 檔案：
   `D:/vivado_projects/ego1_clock/ego1_clock.runs/impl_1/ego1_clock_wrapper.bit`
4. 點選 **Program** 完成燒錄。

---

## EGO1 實體操作與助教驗收方式

| 硬體元件 | `lab0.xdc` 埠名（腳位） | 操作功能 |
| :--- | :--- | :--- |
| 8 位七段顯示器 | `seg7..seg0`, `segment2`, `segment1` | 顯示 24 小時制 **`HH-MM-SS`**（例如 `23-59-59`） |
| 復位鍵 **S6** | `sys_rst_n` (`P15`, 低電位有效) | 按下立即歸零為 **`00-00-00`** |
| 最右撥碼開關 | `sw0` (`R1`) | `0` = 正常計時；`1` = **暫停計時** |
| 最左撥碼開關 | `sw7` (`P5`) | `0` = 正常 1 Hz；`1` = **60x 加速驗收模式**（1 秒走 1 分鐘） |
| 按鍵 **S3** | `btn[3]` (`V1`) | 手動 **小時 +1**（`23 → 00`，已除彈跳） |
| 按鍵 **S2** | `btn[2]` (`R15`) | 手動 **分鐘 +1**（`59 → 00` 不進位小時，已除彈跳） |
| 按鍵 **S0** | `btn[0]` (`R11`) | 手動 **秒數歸零 `00`**（方便精準校時） |
| 狀態 LED | `ld1_0` (`K3`), `ld1_1` (`M1`), `ld1_7` (`K1`) | `ld1_0` = 1 Hz 秒針閃爍；`ld1_1` = 暫停指示；`ld1_7` = 加速模式指示 |

### 快速向助教展示 `23-59-59 → 00-00-00` 跨日進位
1. 確保 `sw0 = 0`、`sw7 = 0`，展示正常 1 秒 1 跳。
2. 撥上 `sw0 = 1` 暫停，按 `btn[3]` 調至 `23`、按 `btn[2]` 調至 `59`（或開啟 `sw7 = 1` 快速跑到 `23-59`）。
3. 撥下 `sw0 = 0`，即可現場觀察 `23-59-58 → 23-59-59 → 00-00-00` 完美歸零！
