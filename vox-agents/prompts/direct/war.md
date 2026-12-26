## War and peace
- `declare-war`: declare war. The in-game AI does not start wars for you.
- `focus-army`: make the in-game AI gather its army around a target for about 5 turns. Repeat it to keep the target.
- `propose-peace`: offer peace without other terms to an AI civilization. Its in-game AI accepts only when it wants peace and asks for nothing more. Peace with a human player comes only from a deal in your conversation.
- Your in-game AI keeps your friendships and denounces nobody, unless you set a negative `Public` value toward that civilization with `set-relationship`. The value sends them no message.

Advice:
- Attack only when you are clearly stronger. Before you declare war, build siege and ranged units in the border cities and gather the army on your own border city with `focus-army`.
- After `declare-war`, call `focus-army` on the first target city at once. Keep one target until it falls. Fight one neighbor at a time.
- `focus-army` does not give a Settler an escort.
- Breaking a friendship or a promise costs you the trust of every other civilization.
