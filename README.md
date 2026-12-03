# nvidia-p40-dual-driver

Run a **Tesla P40 (Pascal)** and a **recent GeForce (e.g. RTX 50 / Blackwell)** on the same Linux kernel, without a VM.

- Blackwell cards only work with NVIDIA's *open* kernel modules.
- Pascal cards only work with the *proprietary* modules, and 580 is the last branch that supports them.
- Both ship as `nvidia.ko`, so normally only one can be loaded.

These scripts take the official 580.178.04 driver, rename its kernel modules to `nvidia_p40` and `nvidia-p40-uvm`, and load them next to the host's regular driver. CUDA programs for the P40 run in a private mount namespace where the P40 looks like the only NVIDIA GPU.

> **Experimental.** This loads an unsupported kernel module: a bug can freeze or crash the machine. Save your work first. Not affiliated with or supported by NVIDIA.

## Tested on

| | |
|---|---|
| Display GPU | RTX 5060, nvidia-open 620.70.06 |
| Compute GPU | Tesla P40, 580.178.04 renamed |
| System | Kali rolling, kernel 7.2.15, GCC 16, systemd 262 |
| Workload | llama.cpp (CUDA 12.9), 27B Q4 model |

`llama-bench`, same card and model: 276 tok/s prompt and 11.4 tok/s generation on the host, against 270 and 11.4 in a VFIO VM with the stock driver.

Nothing else has been tested: no other Pascal/Volta card, no multi-P40 setup, no suspend/resume, no Secure Boot (the modules are unsigned), no long-term stability data.

## Requirements

- A working host driver for the other GPU, and `nvidia-modprobe` installed
- Kernel headers, gcc, make, curl, systemd 254 or later, util-linux
- A P40 that is unbound or bound to `vfio-pci`, and **forced airflow**: the card is passive
- CUDA 12.x builds of your programs: CUDA 13 dropped Pascal

## Usage

```bash
./build.sh                 # download the official driver, rename, build (no root)
sudo ./p40ctl check        # safety checks only
sudo ./p40ctl load         # bind the P40, start the thermal guard
sudo ./p40ctl run /path/to/llama-bench -m model.gguf -ngl 99
sudo ./p40ctl status
sudo ./p40ctl unload       # give the card back (e.g. to vfio-pci)
```

`run` executes the command as your user, not as root. Extra library directories go in `P40_LIBS`: `sudo P40_LIBS=/usr/local/cuda-12.9/lib64 ./p40ctl run ...`

Unless you use `install.sh`, nothing is installed or started at boot, so a reboot undoes everything. Run `./build.sh` again after each kernel update.

### Load the P40 at boot (optional)

```bash
sudo ./install.sh          # then reboot
p40                        # state, temperature, VRAM
p40 nvidia-smi
p40 /path/to/program       # run anything on the P40, no password
sudo ./install.sh --uninstall
```

This copies the scripts and modules to the root-owned `/usr/local/lib/p40` and enables `p40.service`, which loads the driver and the thermal guard, not a workload. The passwordless sudo rule only covers `p40ctl run`, which drops to your user, and `p40ctl status`.

If the machine dies while the driver is loading, the next boot skips it. You can also add `nop40` to the kernel command line. Suspend stays blocked as long as the driver is loaded. After a kernel update, run `./build.sh` and `sudo ./install.sh` again; until then the service fails and the P40 stays unused.

### Good to know

- The host's `nvidia-smi` does not list the P40. Use `p40ctl status` or `p40ctl run nvidia-smi`.
- **Never start a VM that uses the card while `nvidia_p40` is loaded.** Run `unload` first.
- The guard stops every job at 85 °C (`P40_MAX_TEMP`) or when the temperature becomes unreadable. Suspend is blocked while it runs.
- `p40ctl` runs as root: do not add a passwordless sudo rule for it while it sits in a directory your user can write to.

## How it works

`rename-p40.sh` edits only the source part of the driver. The closed `nv-kernel.o_binary` is linked unchanged, and it neither defines nor uses any of the renamed symbols.

| | Stock | Renamed |
|---|---|---|
| Modules | `nvidia`, `nvidia-uvm` | `nvidia_p40`, `nvidia-p40-uvm` |
| Character major | 195 | 196 |
| procfs | `/proc/driver/nvidia*` | `/proc/driver/nvidia_p40`, `nvidia-p40-*` |
| Exported symbols | `nvUvmInterface*`, `nvidia_p2p_*`, ... | `p40_` prefix |
| PCI match | every NVIDIA GPU | `10de:1b38` only, no autoload alias |

`nvidia-modeset` and `nvidia-drm` are not built: the P40 has no display output.

`libcuda` hardcodes `/dev/nvidia0`, `/dev/nvidiactl`, `/proc/driver/nvidia` and reads `/proc/devices`. `p40-run` therefore bind-mounts the P40 versions over those paths in a private mount namespace, hides the host's `nvidia-modprobe` and `nvidia-persistenced` socket, then drops to your user. The rest of the system does not see these mounts.

Pitfalls met along the way: a hardcoded path table in `nv-caps.c` makes module loading fail if it is missed, and renaming `nvidia.ko` without `nvidia-uvm.ko` is not enough for CUDA.

## License

The scripts are under the MIT license. **This repository contains no NVIDIA code or binaries**: `build.sh` downloads the driver from NVIDIA, and its own license applies (copied to `userspace/NVIDIA-LICENSE`). That license allows modifying the parts delivered as source, but not distributing modified headers or binaries. Do not publish the contents of `work/`, `modules/` or `userspace/`.

Developed with the help of Claude Code.
