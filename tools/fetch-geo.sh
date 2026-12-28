#!/usr/bin/env bash
# fetch-geo.sh: the open map data the city is cooked from, into data/raw/geo. Run inside the dev shell. Files already there are kept.
# Sources and licences: docs/research/geodata.md. The city replaces its files now and then; a changed checksum is reported, not refused.
set -euo pipefail
cd "$(dirname "$0")/.."
out=data/raw/geo; mkdir -p "$out"; cd "$out"
city=http://geoportale.comune.torino.it/geodati
wcs='https://geomap.reteunitaria.piemonte.it/ws/taims/rp-01/taimsdtmwcs/wcs_ice_2009_2011_dtm?service=WCS&version=1.0.0&request=GetCoverage&coverage=DTM&crs=EPSG:32632'
get() { # FILE SHA256 or - , then curl arguments
  local f=$1 want=$2; shift 2
  if [[ ! -s $f ]]; then echo "fetching $f"; curl -fsSL --retry 3 -A curl -o "$f.part" "$@"; mv "$f.part" "$f"; fi
  [[ $want == - || $(sha256sum <"$f") == "$want  -" ]] || echo "note: $f is a newer edition than the one the project was built with"
}
read -r -d '' ask <<'Q' || true
[out:json][timeout:120];(
way["railway"~"tram|rail"](45.043,7.660,45.084,7.708);
node["highway"~"street_lamp|traffic_signals|crossing|bus_stop"](45.043,7.660,45.084,7.708);
node["railway"](45.043,7.660,45.084,7.708);
way["highway"](45.043,7.660,45.084,7.708);
way["building:part"](45.043,7.660,45.084,7.708);
node["amenity"~"bench|waste_basket|drinking_water|bicycle_parking|fountain"](45.043,7.660,45.084,7.708);
node["historic"](45.043,7.660,45.084,7.708);
);out tags geom;
Q
get DB_Topografico_GPKG_EPSG32632.zip 6ba9161cb686ff906f399dc8780b2bed6344e0a71cd4cf786640174e22b5ad0f "$city/gpkg/DB_Topografico_GPKG_EPSG32632.zip" & a=$!
get alberate_csv.zip - "$city/zip/alberate_csv.zip" & b=$!
get dtm5.tif - "$wcs&bbox=394003,4989006,398998,4993501&resx=5&resy=5&format=GEOTIFF_16" & c=$!
get dtm10_wide.tif - "$wcs&bbox=393700,4986000,403800,4994400&resx=10&resy=10&format=image/tiff" & d=$!
get osm_wide.json - --data-urlencode "data=$ask" https://overpass-api.de/api/interpreter & e=$!
bad=0; for p in $a $b $c $d $e; do wait "$p" || bad=1; done
((bad)) && { echo "a download failed; run this again" >&2; exit 1; }
[[ -s alberate.csv ]] || python3 -I -c 'import zipfile,sys; z=zipfile.ZipFile("alberate_csv.zip"); n=[x for x in z.namelist() if x.endswith("alberate.csv")][0]; open("alberate.csv","wb").write(z.read(n))'
if [[ ! -s core_wide.gpkg ]]; then
  t=$(mktemp -d); trap 'rm -r "$t"' EXIT
  python3 -I -c 'import zipfile,sys; zipfile.ZipFile("DB_Topografico_GPKG_EPSG32632.zip").extractall(sys.argv[1])' "$t"
  ogr2ogr -f GPKG core_wide.part.gpkg "$(find "$t" -name '*.gpkg' | head -1)" -spat 394700 4988950 398150 4992900
  mv core_wide.part.gpkg core_wide.gpkg
fi
ls -la
