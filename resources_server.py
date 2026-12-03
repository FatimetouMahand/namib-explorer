from contextlib import closing
from http.server import ThreadingHTTPServer

from server import GuardianHandler, connect, initialize, number

RESOURCE_ROUTE = "/api/resource-stock"
MOVEMENT_ROUTE = "/api/resource-movements"

RESOURCES = {
    "water": (10000, False),
    "food": (10000, True),
    "battery": (100, True),
}


def initialize_resources():
    initialize()
    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS food_stock (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                food INTEGER NOT NULL CHECK (food >= 0)
            );

            INSERT OR IGNORE INTO food_stock (id, food) VALUES (1, 0);

            CREATE TABLE IF NOT EXISTS resource_movements (
                id INTEGER PRIMARY KEY,
                resource TEXT NOT NULL,
                change_amount REAL NOT NULL,
                balance REAL NOT NULL,
                recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
        """)


def read_stock(db):
    expedition = db.execute(
        "SELECT water, battery FROM expedition WHERE id = 1"
    ).fetchone()
    food = db.execute(
        "SELECT food FROM food_stock WHERE id = 1"
    ).fetchone()
    return {**dict(expedition), "food": food["food"]}


def record_movement(db, resource, previous, balance):
    change = round(balance - previous, 6)
    if change == 0:
        return

    db.execute(
        """
        INSERT INTO resource_movements (resource, change_amount, balance)
        VALUES (?, ?, ?)
        """,
        (resource, change, balance),
    )


class ResourcesHandler(GuardianHandler):
    def route(self, db, method, path, data):
        if method == "GET" and path == RESOURCE_ROUTE:
            db.execute("BEGIN")
            stock = read_stock(db)
            rows = db.execute("""
                SELECT resource, change_amount, balance, recorded_at
                FROM resource_movements
                ORDER BY id DESC
                LIMIT 20
            """).fetchall()
            return 200, {
                "stock": stock,
                "movements": [dict(row) for row in rows],
            }

        if method == "POST" and path == MOVEMENT_ROUTE:
            return self.change_stock(db, data)

        if method == "PUT" and path == "/api/resources":
            # L’écran Accueil utilise cette route pour corriger les valeurs.
            db.execute("BEGIN IMMEDIATE")
            before = read_stock(db)
            status, payload = super().route(db, method, path, data)

            if status == 200:
                after = read_stock(db)
                for resource in ("water", "battery"):
                    record_movement(db, resource, before[resource], after[resource])

            return status, payload

        return super().route(db, method, path, data)

    def change_stock(self, db, data):
        resource = data.get("resource")
        action = data.get("action")

        if not isinstance(resource, str) or resource not in RESOURCES:
            raise ValueError("Ressource inconnue.")
        if action not in ("add", "consume"):
            raise ValueError("Action inconnue.")

        maximum, integer = RESOURCES[resource]
        quantity = number(
            data,
            "quantity",
            1 if integer else 0.001,
            maximum,
            integer=integer,
        )
        change = quantity if action == "add" else -quantity

        db.execute("BEGIN IMMEDIATE")
        previous = read_stock(db)[resource]
        balance = round(previous + change, 6)

        if balance < 0:
            return 409, {"error": "Stock insuffisant pour ce retrait."}
        if balance > maximum:
            return 409, {"error": f"Le nouveau solde dépasse la limite de {maximum}."}

        if resource == "food":
            db.execute(
                "UPDATE food_stock SET food = ? WHERE id = 1",
                (int(balance),),
            )
        elif resource == "battery":
            db.execute(
                "UPDATE expedition SET battery = ? WHERE id = 1",
                (int(balance),),
            )
        else:
            db.execute(
                "UPDATE expedition SET water = ? WHERE id = 1",
                (balance,),
            )

        record_movement(db, resource, previous, balance)
        return 201, {"balance": balance}


if __name__ == "__main__":
    initialize_resources()
    with ThreadingHTTPServer(("127.0.0.1", 8000), ResourcesHandler) as server:
        print("Desert Guardian · http://127.0.0.1:8000", flush=True)
        server.serve_forever()