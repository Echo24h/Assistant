"""Recipes, shared by the household.

A recipe is written for a number of servings; its ingredients have an
optional quantity and unit. Units are normalized (kg -> g, l -> ml...) so
that the shopping list can add up the same ingredient from two recipes.
"""

# A method of the classes below is named `list`: postpone annotations so that
# `list[dict]` still means the type (needed before Python 3.14).
from __future__ import annotations

import re
import sqlite3

from .products import Products
from .users import User

MAX_TITLE = 200
MAX_INGREDIENTS = 100
MAX_INSTRUCTIONS = 20_000

# Unit written -> (unit stored, factor). Anything else is kept as written.
UNITS = {
    "g": ("g", 1), "gr": ("g", 1), "gramme": ("g", 1), "grammes": ("g", 1),
    "kg": ("g", 1000),
    "ml": ("ml", 1), "cl": ("ml", 10), "dl": ("ml", 100), "l": ("ml", 1000),
    "c. à café": ("tsp", 1), "cc": ("tsp", 1), "cuillère à café": ("tsp", 1), "tsp": ("tsp", 1),
    "c. à soupe": ("tbsp", 1), "cs": ("tbsp", 1), "cuillère à soupe": ("tbsp", 1),
    "tbsp": ("tbsp", 1),
    "pièce": (None, 1), "pièces": (None, 1), "piece": (None, 1), "pieces": (None, 1),
}  # stored units: g, ml, tsp, tbsp, or None (pieces)


NUMBER = re.compile(r"^\s*(\d+/\d+|\d+(?:[.,]\d+)?|[½¼¾])\s*")
FRACTIONS = {"½": 0.5, "¼": 0.25, "¾": 0.75}


def parse_ingredient_line(line: str) -> dict:
    """"500 g de pâtes" -> {"name": "pâtes", "quantity": 500, "unit": "g"}.

    Used by the web page (typed lines) and the URL import (websites give
    ingredients as text). No model: 0 tokens, always the same result.
    """
    text, quantity, unit = line.strip(), None, None
    number = NUMBER.match(text)
    if number:
        quantity, text = to_number(number.group(1)), text[number.end():]
        lower = text.lower()
        for word in sorted(UNITS, key=len, reverse=True):  # "c. à soupe" before "cs"
            if lower.startswith(word + " "):
                unit, text = word, text[len(word):]
                break
    text = re.sub(r"^(de |d'|d’)", "", text.strip(), flags=re.IGNORECASE)
    return clean_ingredient(text, quantity, unit)


def to_number(text: str) -> float:
    if text in FRACTIONS:
        return FRACTIONS[text]
    if "/" in text:
        top, bottom = text.split("/")
        if int(bottom) == 0:
            raise ValueError(f"bad quantity: {text}")
        return int(top) / int(bottom)
    return float(text.replace(",", "."))


def clean_ingredient(name: str, quantity: float | None, unit: str | None) -> dict:
    """Check one ingredient and normalize it: {"name", "quantity", "unit"}."""
    name = re.sub(r"\s+", " ", name.strip())  # the product is found later (products.py)
    if not 0 < len(name) <= 100:
        raise ValueError("ingredient name: 1 to 100 characters")
    if quantity is not None and not quantity > 0:
        raise ValueError(f"quantity of {name}: positive, or null")
    unit = (unit or "piece").strip().lower()
    if unit not in UNITS:  # strict, like the products: quantities must add up
        raise ValueError(f"unit of {name}: g, kg, ml, cl, l, tsp, tbsp or none "
                         "(count cloves, branches, slices... as pieces)")
    unit, factor = UNITS[unit]
    if quantity is not None:
        quantity = quantity * factor
    return {"name": name, "quantity": quantity, "unit": unit}


def check_recipe(title: str, servings: int, ingredients: list[dict],
                 instructions: str) -> tuple[str, list[dict]]:
    """The rules of a recipe, for adding and changing: (clean title, clean ingredients)."""
    title = title.strip()
    if not 0 < len(title) <= MAX_TITLE:
        raise ValueError(f"title: 1 to {MAX_TITLE} characters")
    if not 0 < servings <= 100:
        raise ValueError("servings: 1 to 100")
    if not 0 < len(ingredients) <= MAX_INGREDIENTS:
        raise ValueError(f"ingredients: 1 to {MAX_INGREDIENTS}")
    if len(instructions) > MAX_INSTRUCTIONS:
        raise ValueError(f"instructions: {MAX_INSTRUCTIONS} characters at most")
    items = [clean_ingredient(i["name"], i.get("quantity"), i.get("unit")) for i in ingredients]
    return title, items


class Recipes:
    def __init__(self, conn: sqlite3.Connection, user: User, products: Products):
        self.conn = conn
        self.me = user.id
        self.products = products

    def add(self, title: str, servings: int, ingredients: list[dict],
            instructions: str = "", source_url: str | None = None) -> dict:
        """ingredients: [{"name", "quantity", "unit"}] (quantity and unit may be None)."""
        title, items = check_recipe(title, servings, ingredients, instructions)
        self.products.check_known([i["name"] for i in items])
        with self.conn:  # the recipe and all its ingredients, or nothing
            cur = self.conn.execute(
                "INSERT INTO recipes (title, servings, instructions, source_url, created_by) "
                "VALUES (?, ?, ?, ?, ?)",
                (title, servings, instructions.strip(), source_url, self.me),
            )
            self._insert_ingredients(cur.lastrowid, items)
        return self.get(cur.lastrowid)

    def update(self, recipe_id: int, title: str | None = None, servings: int | None = None,
               ingredients: list[dict] | None = None,
               instructions: str | None = None) -> dict:
        """Change a recipe. None = keep as it is. New ingredients replace the
        old ones (all of them: the list is given in full)."""
        current = self.get(recipe_id)
        if current is None:
            raise ValueError(f"No recipe with id {recipe_id}.")
        title = current["title"] if title is None else title
        servings = current["servings"] if servings is None else servings
        instructions = current["instructions"] if instructions is None else instructions
        title, items = check_recipe(title, servings,
                                    current["ingredients"] if ingredients is None else ingredients,
                                    instructions)
        if ingredients is not None:
            self.products.check_known([i["name"] for i in items])
        with self.conn:  # the recipe and its new ingredients, or nothing
            self.conn.execute(
                "UPDATE recipes SET title = ?, servings = ?, instructions = ? WHERE id = ?",
                (title, servings, instructions.strip(), recipe_id),
            )
            if ingredients is not None:
                self.conn.execute("DELETE FROM recipe_ingredients WHERE recipe_id = ?",
                                  (recipe_id,))
                self._insert_ingredients(recipe_id, items)
        return self.get(recipe_id)

    def _insert_ingredients(self, recipe_id: int, items: list[dict]) -> None:
        """Runs inside the caller's transaction."""
        self.conn.executemany(
            "INSERT INTO recipe_ingredients (recipe_id, position, product_id, quantity, unit) "
            "VALUES (?, ?, ?, ?, ?)",
            [(recipe_id, n, self.products.id_for(i["name"]), i["quantity"], i["unit"])
             for n, i in enumerate(items)],
        )

    def add_imported(self, recipe: dict) -> dict:
        """A recipe from a website (recipe_import.py). Strict like the rest:
        ingredients that match no product are NOT invented; they are kept,
        as text, at the end of the instructions, to check by hand."""
        known = [i for i in recipe["ingredients"] if self.products.catalog.find(i["name"])]
        unknown = [i["name"] for i in recipe["ingredients"] if i not in known]
        instructions = recipe["instructions"]
        if unknown:
            instructions += "\n\nIngrédients non reconnus : " + ", ".join(unknown)
        if not known:
            raise ValueError("No ingredient of this recipe is a known product: "
                             + ", ".join(unknown))
        return self.add(recipe["title"], recipe["servings"], known, instructions[:MAX_INSTRUCTIONS],
                        recipe["source_url"])

    def list(self, search: str | None = None) -> list[dict]:
        """Titles only (short = fewer tokens). search: part of the title."""
        sql, params = "SELECT id, title, servings FROM recipes", []
        if search:
            sql += " WHERE title LIKE ?"
            params.append(f"%{search.strip()}%")
        sql += " ORDER BY title COLLATE NOCASE"
        return [dict(row) for row in self.conn.execute(sql, params)]

    def get(self, recipe_id: int) -> dict | None:
        row = self.conn.execute(
            "SELECT id, title, servings, instructions, source_url FROM recipes WHERE id = ?",
            (recipe_id,),
        ).fetchone()
        if row is None:
            return None
        recipe = dict(row)
        recipe["ingredients"] = [dict(i) for i in self.conn.execute(
            "SELECT p.name, r.quantity, r.unit FROM recipe_ingredients r "
            "JOIN products p ON p.id = r.product_id "
            "WHERE r.recipe_id = ? ORDER BY r.position", (recipe_id,))]
        return recipe

    def delete(self, recipe_id: int) -> bool:
        with self.conn:
            cur = self.conn.execute("DELETE FROM recipes WHERE id = ?", (recipe_id,))
        return cur.rowcount == 1
