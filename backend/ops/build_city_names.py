"""Rebuild the small offline spelling list from the pinned GeoNames snapshot."""
import gzip
from importlib.metadata import version
from pathlib import Path

from geonamescache import GeonamesCache


if __name__ == "__main__":
    if version("geonamescache") != "3.0.2":
        raise SystemExit("Install geonamescache==3.0.2 in a development environment")
    cities = GeonamesCache(min_city_population=15000).get_cities()
    names = sorted({city["name"] for city in cities.values()})
    output = Path(__file__).resolve().parents[1] / "memory" / "city_names.txt.gz"
    with output.open("wb") as dest, gzip.GzipFile(filename="", mode="wb", fileobj=dest, mtime=0) as stream:
        stream.write(("\n".join(names) + "\n").encode("utf-8"))
    print(f"{len(names)} city names, {output.stat().st_size} bytes")
