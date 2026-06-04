# Coder GUI Envbuilder Template

This repository contains a Coder Terraform template for a **Linux arm64** workspace that includes:

- **code-server** (VS Code in the browser)
- Python with **`tkinter`** (`python3-tk` installed)
- Browser-accessible Linux GUI via **Xvfb + x11vnc + noVNC**

## Files

- `main.tf` - Coder template resources
- `Dockerfile` - workspace image build
- `startup.sh` - starts GUI stack + code-server

## What gets created

- A Linux **arm64** Coder agent/container.
- `code-server` app exposed on port `13337`.
- `GUI (noVNC)` app exposed on port `6080`.
- A persistent `/home/coder` Docker volume.
- Workspace parameters with defaults suitable for GUI use:
  - CPU: `2`
  - Memory: `4 GB`
  - Disk (expected): `20 GB` (informational for Docker volume-backed storage)

## Accessing the workspace

After creating a workspace from this template in Coder:

1. Open the **code-server** app to use VS Code in the browser.
2. Open the **GUI (noVNC)** app to view Linux GUI windows.

## Tkinter check

From a terminal in the workspace:

```bash
python3 -c "import tkinter as tk; tk.Tk().mainloop()"
```

A Tk window should appear inside the **GUI (noVNC)** browser tab.
