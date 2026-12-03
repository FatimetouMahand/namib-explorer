import math
from contextlib import closing
from http.server import ThreadingHTTPServer

from health_server import HealthHandler, initialize_health
from server import connect, label, number

HOST = "127.0.0.1"
PORT = 8000
MAP_ROUTE = "/api/map/geographic"
CLEAR_WAYPOINTS_ROUTE = "/api/map/geographic/waypoints"


def initialize_navigation():
    initialize_health()

    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS geographic_points (
                id INTEGER PRIMARY KEY,
                label TEXT NOT NULL,
                latitude REAL NOT NULL CHECK (latitude BETWEEN -85 AND 85),
                longitude REAL NOT NULL CHECK (longitude BETWEEN -180 AND 180),
                kind TEXT NOT NULL
                    CHECK (kind IN ('point', 'camp', 'destination'))
            );

            CREATE UNIQUE INDEX IF NOT EXISTS geographic_endpoints
            ON geographic_points(kind)
            WHERE kind IN ('camp', 'destination');

            CREATE TABLE IF NOT EXISTS geographic_waypoints (
                position INTEGER PRIMARY KEY,
                point_id INTEGER NOT NULL UNIQUE
            );
        """)


def segment_km(first, second):
    lat_a = math.radians(first["latitude"])
    lat_b = math.radians(second["latitude"])
    lat_delta = lat_b - lat_a
    lon_delta = math.radians(second["longitude"] - first["longitude"])

    value = (
        math.sin(lat_delta / 2) ** 2
        + math.cos(lat_a) * math.cos(lat_b) * math.sin(lon_delta / 2) ** 2
    )
    return 6371.0088 * 2 * math.asin(math.sqrt(min(1, max(0, value))))


class NavigationHandler(HealthHandler):
    def route(self, db, method, path, data):
        if path == MAP_ROUTE and method == "GET":
            return self.read_map(db)

        if path == MAP_ROUTE and method == "POST":
            return self.save_point(db, data)

        if path == CLEAR_WAYPOINTS_ROUTE and method == "DELETE":
            db.execute("BEGIN IMMEDIATE")
            removed = db.execute("DELETE FROM geographic_waypoints").rowcount
            return 200, {"removed": removed}

        return super().route(db, method, path, data)

    def read_map(self, db):
        db.execute("BEGIN")

        mission = db.execute("""
            SELECT title, departure, destination, distance
            FROM expedition
            WHERE id = 1
        """).fetchone()

        if mission is None:
            return 404, {"error": "Mission introuvable."}

        points = [
            dict(row)
            for row in db.execute("""
                SELECT point.id, point.label, point.latitude, point.longitude,
                       CASE WHEN waypoint.position IS NULL THEN point.kind
                            ELSE 'waypoint' END AS kind,
                       waypoint.position AS waypoint_order
                FROM geographic_points AS point
                LEFT JOIN geographic_waypoints AS waypoint
                    ON waypoint.point_id = point.id
                ORDER BY point.id
            """)
        ]

        camp = next((point for point in points if point["kind"] == "camp"), None)
        destination = next(
            (point for point in points if point["kind"] == "destination"),
            None,
        )
        waypoints = sorted(
            (point for point in points if point["kind"] == "waypoint"),
            key=lambda point: point["waypoint_order"],
        )

        planned = []
        planned_km = None
        if camp is not None and destination is not None:
            planned = [camp, *waypoints, destination]
            planned_km = sum(
                segment_km(a, b) for a, b in zip(planned, planned[1:])
            )

        return 200, {
            "expedition": dict(mission),
            "points": points,
            "planned_route": {
                "points": planned,
                "distance_km": planned_km,
                "waypoint_count": len(waypoints),
            },
        }

    def save_point(self, db, data):
        kind = data.get("kind")
        if kind not in ("point", "camp", "destination", "waypoint"):
            raise ValueError("Type de point invalide.")

        name = label(data, "label")
        latitude = number(data, "latitude", -85, 85)
        longitude = number(data, "longitude", -180, 180)

        db.execute("BEGIN IMMEDIATE")

        if kind in ("camp", "destination"):
            db.execute("""
                INSERT INTO geographic_points (label, latitude, longitude, kind)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(kind) WHERE kind IN ('camp', 'destination')
                DO UPDATE SET
                    label = excluded.label,
                    latitude = excluded.latitude,
                    longitude = excluded.longitude
            """, (name, latitude, longitude, kind))

            row = db.execute("""
                SELECT id FROM geographic_points WHERE kind = ?
            """, (kind,)).fetchone()
            return 200, {"id": row["id"]}

        cursor = db.execute("""
            INSERT INTO geographic_points (label, latitude, longitude, kind)
            VALUES (?, ?, ?, 'point')
        """, (name, latitude, longitude))

        if kind == "waypoint":
            db.execute("""
                INSERT INTO geographic_waypoints (position, point_id)
                VALUES (
                    (SELECT COALESCE(MAX(position), 0) + 1
                     FROM geographic_waypoints),
                    ?
                )
            """, (cursor.lastrowid,))

        return 201, {"id": cursor.lastrowid}


if __name__ == "__main__":
    initialize_navigation()

    with ThreadingHTTPServer((HOST, PORT), NavigationHandler) as server:
        print(f"Desert Guardian · http://{HOST}:{PORT}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nServeur arrêté.", flush=True)