# acccal — Auto-Calibration addon for ACC
![info](https://img.shields.io/badge/coverage-95%25-brightgreen)![inf](https://img.shields.io/badge/as%20of%20build%201742%2B-00FF67)




**`acccal`** is a lightweight, zero-background-process auto-calibration manager for rooted Android devices running **Advanced Charging Controller (ACC)** (including modern forks like **Seyedehsanhadi's ACC** and official **VR25** builds).

When you cap your daily charge at 80%–85% using ACC, Android's battery fuel gauge can gradually drift over time. `acccal` hooks directly into ACC's native pause/loop system to automatically schedule periodic **100% top-end calibration charges**—and immediately restores your normal daily charge limit afterward.

---

## Features

- **0 Background Processes:** Operates via ACC's native hooks (`loop` `: $(... edgecheck)` *{build 1610+}*, `loopCmd`, `runCmdOnPause`) for zero background drain.
* **Modern ACC Compatible:** Uses `acc -f 100 -a` so ACC automatically applies and resumes your normal daily charging limits once 100% is reached.
- **Smart Charge Guards & Alerts:** Restrict auto-calibration to low plug-in percentages (`maxcap`, *default is 60%*) *{build 1400+}* and get a status bar reminder to plug in when calibration is due (`notifycap`). *{build 1450+}*
* **Flexible Trigger Modes:**
  * **Cycles Mode (Default):** Calibrates every **25 battery cycles** (with a built-in 45-day stalled-cycle safety net).
  * **Days Mode:** Calibrates strictly every **N days** (ideal for Samsung/Huawei kernels that hide `cycle_count`).
  * **Monthly Mode:** Calibrates once per month on or after your chosen day (`01`–`28`).
- **Thermal Calibration Guard (`maxtemp`):** Defers 100% calibration without consuming cooldowns if battery temperature exceeds your threshold (`0-60°C`, tenths-of-°C precision) and automatically retries mid-charge once cooled. *{build 1601+, tenths-of-°C & retry on build 1610–1701}*
- **24-Hour Completion Verification:** Tracks triggered calibrations (`cal_verify_pending`) and logs confirmation (`>= 99%`) or expiration warnings (`> 24h`). *{build 1601+}* (plus reported charge_full mAh capacity *{build 1742+}*)
- **Configurable Stalled-Cycle Safety Net (`fallbackdays`):** Customizes or disables (`0-365`) the elapsed-days backup trigger in `cycle` mode (default `45`). *{build 1601+}*
- **Smart Failsafes:** Automatically detects kernel `cycle_count` resets, prevents duplicate triggers via a 12-hour cooldown *(no false lockout on failed `acc` runs in build 1607+)* and atomic concurrency lock *{build 1700+}*, uses atomic config writes *{build 1700+}*, validates system clock sync, and backs up `config.txt` to `config.txt.bak` before touching anything.

---

## Requirements

* **Advanced Charging Controller (ACC)** installed and initialized
  * *if you can't choose which, go with [seyedehsanhadi/acc](https://www.github.com/seyedehsanhadi/acc)*
* **Base requirements found on [vr-25/acc](https://github.com/vr-25/acc#prerequisites)**

---

## Installation & Upgrading

> [!WARNING]
> **On Newer Pixel / Tensor Devices:** Use `acccal hook auto` only. Devices using `google,charger` (`charge_stop_level`) bypass `runCmdOnPause`, so `hook pause` will not trigger. ***{build 1610+}***

> [!NOTE]
> **Practical** releases are preferred for hassle-free automatic use, while `rc` builds may have purposes even if not **TESTED YET** *(`beta` and earlier builds are kept for source reference only; device compatibility may vary)*.

1. Download the latest **acccal** installer to your `/sdcard` folder.

2. Navigate to your Downloads *(or any)* folder and run the installer on your terminal:
      ```sh
   su -c "sh /sdcard/<YOUR FOLDER>/acccal_<YOUR VERSION>.sh"
   ```
   *(Note: Replace `<YOUR FOLDER>` and `<YOUR VERSION>` with your actual folder destination and file version)*

### Quick Start & Troubleshooting

- **Recommended safety guards:**
  ```sh
  su -c "acccal maxtemp 40"      # Pause calibration above 40°C (auto mode)
  su -c "acccal notifycap 15"    # Alert at 15% when unplugged & due (auto mode)
  ```
- **Cancel an active 100% calibration early:**
  ```sh
  su -c "acccal off && acc -f 0 && acccal on"
  ```

---

## CLI Preview Commands
*For all commands, install the `.sh` and run `acccal --help`.*

| Command | Description |
| :--- | :--- |
| `acccal status` | Check active hook status, mode, and current vs. last calibrated cycle |
| `acccal hook <auto\|pause>` <details> *{build 1520+}* </details> | 2 (1 legacy) choices --- 1.`auto` <details> (ACC `loop` `: $(... edgecheck)` *{build 1610+}* / `loopCmd` *{default on build 1605+}*) </details> 2.`pause` <details> (`runCmdOnPause`, *{default on before build 1605}*) </details> |
| `acccal cycle <N>` | Calibrate every `N` battery cycles (e.g., `acccal cycle 25`) |
| `acccal fallbackdays <0-365>` <details> *{build 1600+}* </details> | Stalled-cycle backup timer in days (`0` = off, default `45`) 
| `acccal days <N>` | Calibrate every `N` days (e.g., `acccal days 30`) |
| `acccal monthly <DD>` | Calibrate on or after day `DD` of each month (`01`–`28`) |
| `acccal maxcap <1-100>` <details> *{build 1400+}* </details> | <details><summary>Requires</summary>*(Requires `acccal hook auto` **{build 1520+}** or `loopCmd`)* </details> Only auto-calibrate when plugged in at or below `%` (`100` = off) |
| `acccal maxtemp <0-60>` <details> *{build 1600+}* </details> | Defer calibration if battery temp exceeds °C (`0` = off) |
| `acccal notifycap <0-50>` <details> *{build 1450+, **Android 10+**}* </details> | <details><summary>Requires</summary>*(Requires `acccal hook auto` **{build 1520+}** or `loopCmd`)*</details> Alert when unplugged at or below `%` and calibration is due (`0` = off) |
| `acccal startnotify <0\|1>` <details> *{build 1741+}* </details> | Notify when 100% calibration starts (`0` = off, `1` = on) |
| `acccal on` | Re-enable auto-calibration and attach the ACC hook |
| `acccal off` | Pause auto-calibration and cleanly remove the ACC hook |
| `acccal now [--force]` | Force a one-time 100% calibration immediately and reset baseline (`--force` <details><summary>in build</summary>{build 1528+}</details> arms a 100% calibration while unplugged that activates once you plug in (and updates baselines after reaching >= 99%) <details><summary>in build</summary>{build 1733+}</details>) |
| `acccal uninstall [--all]` | Remove hook & script (`--all` to wipe config, logs and backups) |

---

## Credits
* **Script & Logic:** **Created with Google Gemini**
* **ACC Core:** `vr-25` & `seyedehsanhadi`
