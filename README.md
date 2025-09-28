
# SeedPSD Update & Plotting Pipeline

This repository contains scripts to **update SeedPSD data** from SDS MiniSEED archives and generate **PSD histogram plots** for all advertised channels.

---

## ?? Folder structure

- `update_data.sh` ? Ingest MiniSEED files into SeedPSD (daily, per date, or per year).  
- `update_range.sh` ? Wrapper to run `update_data.sh` for a range of years in parallel.  
- `parse_all.py` ? Fetch advertised channels from EIDA StationXML and save metadata:
  - `valid_channels.txt` ? List of advertised channels (NET.STA.LOC.CHA).  
  - `channel_start.json` ? Mapping of each channel ? start date.  
  - `stations.json` ? Station metadata (lat/lon/elev + channel list).  
- `make_plots.sh` ? Generate **5 plots per channel** (`week.jpg`, `two_weeks.jpg`, `month.jpg`, `year.jpg`, `full.jpg`).  

---

## ?? Requirements

- [SeedPSD](https://gitlab.com/resif/seedpsd) (`seedpsd-cli` must be in PATH)  
- [ObsPy](https://docs.obspy.org/)  
- `jq` (JSON parser, used by `make_plots.sh`)  
- `uv` (to run Python scripts like `parse_all.py`)  
- GNU `parallel` (optional, otherwise `xargs` is used)  

On Debian/Ubuntu:

```bash
sudo apt-get update
sudo apt-get install -y jq parallel
```

---

## ?? Usage

### 1. Update SeedPSD data

Update yesterday:

```bash
bash update_data.sh
```

Update a specific date:

```bash
bash update_data.sh --date 2025-09-24
```

Update an entire year:

```bash
bash update_data.sh --year 2024
```

Update a range of years (20082023):

```bash
bash update_range.sh 2008 2023
```

---

### 2. Generate plots

Generate plots for **all channels**:

```bash
bash make_plots.sh
```

Filter by network:

```bash
bash make_plots.sh HL
```

Limit to first N channels (for testing):

```bash
bash make_plots.sh "" 5
```

---

## ?? Output

Plots are stored in:

```
/darrays/qc-working/images/NET/STATION/CHANNEL/
```

Each channel has 5 plots:
- `week.jpg`
- `two_weeks.jpg`
- `month.jpg`
- `year.jpg`
- `full.jpg` (starts at channels advertised start time)

Logs are stored in:

```
/darrays/qc-working/logs/
```

---

## ?? Next steps

- Add a static website generator (`build_web.py`) to display stations and plots with filters.  
- Automate daily + weekly runs via cron.  
