# acccal — Zero-Daemon Auto-Calibration Manager for ACC

**`acccal`** is a lightweight, zero-background-process auto-calibration manager for rooted Android devices running **Advanced Charging Controller (ACC)** (including modern forks like **Seyedehsanhadi's ACC** and official **VR25** builds).

When you cap your daily charge at 80%–85% using ACC, Android's battery fuel gauge can gradually drift over time. `acccal` hooks directly into ACC's native pause/loop system to automatically schedule periodic **100% top-end calibration charges**—and immediately restores your normal daily charge limit afterward.

---

## ✨ Features

* **0 Background Processes:** Runs strictly via ACC's native `loopCmd` or `runCmdOnPause` hooks—zero battery drain and no background daemons.
* **Modern ACC Compatible:** Uses `acc -f 100 -a` so ACC automatically applies and resumes your normal daily charging limits once 100% is reached.
* **Flexible Trigger Modes:**
  * **Cycles Mode (Default):** Calibrates every **25 battery cycles** (with a built-in 45-day stalled-cycle safety net).
  * **Days Mode:** Calibrates strictly every **N days** (ideal for Samsung/Huawei kernels that hide `cycle_count`).
  * **Monthly Mode:** Calibrates once per month on or after your chosen day (`01`–`28`).
* **Smart Failsafes:** Automatically detects kernel `cycle_count` resets, prevents duplicate triggers via a 12-hour cooldown, validates system clock sync, and backs up `config.txt` to `config.txt.bak` before touching anything.

---

## 📋 Requirements

* Rooted Android device (**Magisk**, **KernelSU**, or **APatch**)
* **Advanced Charging Controller (ACC)** installed and initialized
* Terminal app (such as **Termux**)

---

## 🚀 Installation & Upgrading

> **Note:** Always use **v1.3 (Build 1302)** or newer. Older `v1.2` builds lack the `-a` auto-resume flag required by newer ACC forks. If you are upgrading from `v1.2`, simply run the new installer—your existing `cal.conf` settings will be preserved automatically.

1. Download the latest **acccal** installer to your `/sdcard` folder.

2. Navigate to your Downloads *(or any)* folder and run the installer on your terminal:
      ```sh
   su -c "sh /sdcard/<YOUR FOLDER>/acccal_v1-<YOUR VERSION>.sh"
   ```
   *(Note: Replace `<YOUR FOLDER>` and `<YOUR VERSION>` with your actual folder and file version)*
`


---

## 🛠️ CLI Commands

Once installed, you can manage `acccal` from any root shell (`su`):

| Command | Description |
| :--- | :--- |
| `acccal status` | Check active hook status, mode, and current vs. last calibrated cycle |
| `acccal cycle <N>` | Calibrate every `N` battery cycles (e.g., `acccal cycle 25`) |
| `acccal days <N>` | Calibrate every `N` days (e.g., `acccal days 30`) |
| `acccal monthly <DD>` | Calibrate on or after day `DD` of each month (`01`–`28`) |
| `acccal now` | Force a one-time 100% calibration immediately and reset baseline |
| `acccal log` | View calibration history and error logs (`acccal log clear` to wipe) |
| `acccal off` | Pause auto-calibration and cleanly remove the ACC hook |
| `acccal on` | Re-enable auto-calibration and attach the ACC hook |
| `acccal uninstall` | Remove hooks, symlinks, logs, and all `acccal` files |

---

## ⚠️ Recommended Device Settings

To prevent Android from blocking `acccal` during a scheduled 100% calibration, **disable any stock OS charging limiters** so only ACC manages charging:
* **Samsung:** Disable *Battery Protection* (80% cap)
* **Google Pixel:** Disable *Adaptive Charging*
* **Xiaomi / Poco / Redmi:** Disable *Optimized Charging*
* **OnePlus / Oppo / Realme:** Disable *Optimized Night Charging* / *80% Limit*
* **Custom ROMs:** Disable built-in *Charging Control* in Settings → Battery

---

## 🙌 Credits
* **Script & Logic:** Created with Google Gemini
* **ACC Core:** VR25 & Seyedehsanhadi (ACC fork)
