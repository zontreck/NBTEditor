/// A made-up player, small but with something of every type, to look around in.
const exampleSnbt = '''
{
  DataVersion: 3955,
  Name: "Alex",
  UUID: [I; -132296786, 2112623056, -1486552928, -920753162],
  Dimension: "minecraft:overworld",
  Pos: [128.5d, 71.0d, -342.25d],
  Rotation: [90.0f, 12.5f],
  Health: 18.5f,
  OnGround: 1b,
  Air: 300s,
  XpLevel: 27,
  WorldSeed: -4172144997902289642L,
  abilities: {mayfly: 0b, flying: 0b, walkSpeed: 0.1f, flySpeed: 0.05f},
  Inventory: [
    {
      Slot: 0b, id: "minecraft:diamond_sword", count: 1,
      components: {
        "minecraft:custom_name": '{"text":"Moonlight","color":"aqua"}',
        "minecraft:enchantments": {levels: {"minecraft:sharpness": 5}},
      }
    },
    {Slot: 1b, id: "minecraft:torch", count: 42},
    {Slot: 2b, id: "minecraft:cooked_beef", count: 16},
  ],
  EnderItems: [],
  recentBiomes: [B; 1b, 4b, 4b, 21b],
  explored: [L; 72057594037927936L, 1152921504606846976L, -1L],
}
''';
