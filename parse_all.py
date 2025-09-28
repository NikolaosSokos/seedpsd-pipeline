#!/usr/bin/env python3
from obspy import read_inventory
import requests
from datetime import datetime
from io import BytesIO
import sys, json

def main():
    # --- Step 1: Build URL ---
    today = datetime.utcnow().strftime("%Y-%m-%dT00:00:00")
    url = (
        "https://eida.gein.noa.gr/fdsnws/station/1/query"
        f"?level=channel&endafter={today}&nodata=404"
    )
    print(f"Fetching station list from:\n  {url}")

    # --- Step 2: Download StationXML ---
    try:
        resp = requests.get(url, timeout=60)
        resp.raise_for_status()
    except Exception as e:
        print(f"Error fetching station XML: {e}", file=sys.stderr)
        sys.exit(1)

    # --- Step 3: Parse StationXML ---
    try:
        inv = read_inventory(BytesIO(resp.content), format="STATIONXML")
    except Exception as e:
        print(f"Error parsing StationXML: {e}", file=sys.stderr)
        sys.exit(1)

    # --- Step 4: Collect info ---
    codes = []
    start_times = {}
    stations_meta = {}

    for net in inv:
        for sta in net:
            sta_key = f"{net.code}.{sta.code}"
            stations_meta.setdefault(sta_key, {
                "network": net.code,
                "station": sta.code,
                "latitude": sta.latitude,
                "longitude": sta.longitude,
                "elevation": sta.elevation,
                "channels": []
            })

            for cha in sta:
                code = f"{net.code}.{sta.code}.{cha.location_code}.{cha.code}"
                codes.append(code)

                # Start date per channel
                if cha.start_date:
                    start_times[code] = cha.start_date.strftime("%Y-%m-%d")
                else:
                    start_times[code] = "2000-01-01"

                # Add channel to station metadata
                stations_meta[sta_key]["channels"].append({
                    "location": cha.location_code,
                    "code": cha.code,
                    "start_date": start_times[code]
                })

    # --- Step 5: Outputs ---
    print(f"Found {len(codes)} active channels")
    print("First 20 channels:")
    for code in codes[:20]:
        print("  ", code)

    with open("valid_channels.txt", "w") as f:
        for code in codes:
            f.write(code + "\n")

    with open("channel_start.json", "w") as f:
        json.dump(start_times, f, indent=2)

    with open("stations.json", "w") as f:
        json.dump(stations_meta, f, indent=2)

    print(f"\nWrote channel list to valid_channels.txt")
    print(f"Wrote channel start times to channel_start.json")
    print(f"Wrote station metadata to stations.json")

if __name__ == "__main__":
    main()
