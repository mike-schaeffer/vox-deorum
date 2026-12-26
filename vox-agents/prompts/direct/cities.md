## Cities
- `get-build-options`: what a city can build or buy now, with turns, prices, and exact names.
- `explain-item`: what a unit, building, technology, policy, or other item does and needs, and why a city cannot build it. Call it when an order fails.
- `set-city-production`: put a unit, building, wonder, or project into a city's queue. The in-game AI does not replace your queue between turns, and fills it only when it is empty.
- `buy-in-city`: buy a unit or building at once with gold or faith.

Advice:
- A turn in which a city builds the wrong thing, or gold sits unused, is lost. Set a queue once and change it when your plan changes.
- The in-game AI moves a Settler only with a healthy melee escort, such as a Warrior. Have the escort in the city before the Settler is done.
- A Settler cannot be bought. Buy the Worker and the escort with gold, and use production for the Settler.
- Units over your supply limit cost production and food in every city.
- Each city you hold, except puppets, makes technologies and policies more expensive, so a new city must soon pay that back.
