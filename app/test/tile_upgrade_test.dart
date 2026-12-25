import 'package:iris_studio/nbt.dart';
import 'package:iris_studio/snbt.dart';
import 'package:iris_studio/tile_upgrade.dart';
import 'package:test/test.dart';

String upgraded(int version, String fields) => snbt(Nbt.compound(_sorted(currentTile(readSnbt(fields), version))));

Map<String, Nbt> _sorted(Map<String, Nbt> fields) => <String, Nbt>{
  for (final String key in fields.keys.toList()..sort()) key: _inOrder(fields[key]!),
};

Nbt _inOrder(Nbt tag) => switch (tag.value) {
  final Map<String, Nbt> fields => Nbt.compound(_sorted(fields)),
  final List<Nbt> entries => Nbt.list(<Nbt>[for (final Nbt entry in entries) _inOrder(entry)]),
  _ => tag,
};

/// What Minecraft 26.4.1 itself makes of the fields on the left.
void main() {
  const Map<String, (int, String, String)> cases = <String, (int, String, String)>{
    'signs with one side': (
      2730,
      r'''{Text1:'{"text":"a","color":"red","clickEvent":{"action":"run_command","value":"/say a"}}',Text2:'[{"text":"a"},{"text":"b"}]',Text3:'"c"',Text4:'',Color:'red',GlowingText:1b}''',
      '{front_text:{color:"red",has_glowing_text:1b,messages:[{click_event:{action:"run_command",command:"/say a"},color:"red",text:"a"},{extra:[{text:"b"}],text:"a"},{text:"c"},{text:""}]}}',
    ),
    'signs whose texts are JSON': (
      3578,
      r'''{is_waxed:0b,front_text:{color:'black',has_glowing_text:0b,messages:['{"text":"a"}','""','"b"','{"text":""}']}}''',
      '{front_text:{color:"black",has_glowing_text:0b,messages:["a","","b",""]},is_waxed:0b}',
    ),
    'signs of today': (4325, '{front_text:{messages:["a","","",""]}}', '{front_text:{messages:["a","","",""]}}'),
    'banners': (
      3578,
      "{Patterns:[{Pattern:'mr',Color:9},{Pattern:'bs',Color:8},{Pattern:'cbo',Color:15}]}",
      '{patterns:[{color:"cyan",pattern:"minecraft:rhombus"},{color:"light_gray",pattern:"minecraft:stripe_bottom"},{color:"black",pattern:"minecraft:curly_border"}]}',
    ),
    'heads': (
      2580,
      "{SkullOwner:{Id:[I;1,2,3,4],Name:'n',Properties:{textures:[{Value:'abc',Signature:'s'}]}}}",
      '{profile:{id:[I;1,2,3,4],name:"n",properties:[{name:"textures",signature:"s",value:"abc"}]}}',
    ),
    'heads by name': (2580, "{SkullOwner:'n'}", '{profile:{name:"n"}}'),
    'pots': (
      3700,
      "{sherds:['minecraft:a','minecraft:b','minecraft:c','minecraft:brick']}",
      '{sherds:{back:{id:"minecraft:a"},front:{id:"minecraft:brick"},left:{id:"minecraft:b"},right:{id:"minecraft:c"}}}',
    ),
    'bees': (
      2865,
      "{FlowerPos:{X:1,Y:2,Z:3},Bees:[{MinOccupationTicks:2400,TicksInHive:5,EntityData:{id:'minecraft:bee',Age:0,HivePos:{X:1,Y:2,Z:3}}}]}",
      '{bees:[{entity_data:{Age:0,id:"minecraft:bee"},min_ticks_in_hive:2400,ticks_in_hive:5}]}',
    ),
    'spawners': (
      2580,
      "{Delay:5s,SpawnData:{id:'minecraft:blaze'},SpawnPotentials:[{Entity:{id:'minecraft:blaze'},Weight:2}]}",
      '{Delay:5s,SpawnData:{entity:{id:"minecraft:blaze"}},SpawnPotentials:[{data:{entity:{id:"minecraft:blaze"}},weight:2}]}',
    ),
    'spawners of today': (3465, "{SpawnData:{entity:{id:'minecraft:zombie'}},SpawnPotentials:[]}", '{SpawnData:{entity:{id:"minecraft:zombie"}},SpawnPotentials:[]}'),
    'furnaces': (
      2580,
      '{BurnTime:100s,CookTime:50s,CookTimeTotal:200s,Items:[]}',
      '{Items:[],cooking_time_spent:50s,cooking_total_time:200s,lit_time_remaining:100s,lit_total_time:100s}',
    ),
    'items': (
      2580,
      r'''{Items:[{Slot:0b,id:'minecraft:bow',Count:1b,tag:{Damage:3,Unbreakable:1b,CustomModelData:14,display:{Name:'{"text":"A","italic":false}',Lore:['"x"']},Enchantments:[{id:'minecraft:power',lvl:3s}]}},{Slot:2b,id:'minecraft:potion',Count:2b,tag:{Potion:'minecraft:harming'}}]}''',
      '{Items:[{Slot:0b,components:{"minecraft:custom_model_data":{floats:[14.0f]},"minecraft:custom_name":{italic:0b,text:"A"},"minecraft:damage":3,"minecraft:enchantments":{"minecraft:power":3},"minecraft:lore":["x"],"minecraft:unbreakable":{}},count:1,id:"minecraft:bow"},{Slot:2b,components:{"minecraft:potion_contents":{potion:"minecraft:harming"}},count:2,id:"minecraft:potion"}]}',
    ),
    'books': (
      2580,
      r'''{Page:0,Book:{id:'minecraft:written_book',Count:1b,tag:{title:'T',author:'P',generation:3,resolved:1b,pages:['{"text":"a","hoverEvent":{"action":"show_text","contents":"E"}}','"q"']}}}''',
      '{Book:{components:{"minecraft:written_book_content":{author:"P",generation:3,pages:[{raw:{hover_event:{action:"show_text",value:"E"},text:"a"}},{raw:"q"}],resolved:1b,title:{raw:"T"}}},count:1,id:"minecraft:written_book"},Page:0}',
    ),
    'names and texts in components': (
      3839,
      r'''{Book:{id:'minecraft:written_book',count:1,components:{'minecraft:written_book_content':{pages:[{raw:'"I dont"'}],author:'P',title:{raw:'Sand'}},'minecraft:item_name':'"n"'}},components:{'minecraft:hide_additional_tooltip':{},'minecraft:item_name':'{"text":"b"}'}}''',
      '{Book:{components:{"minecraft:item_name":"n","minecraft:written_book_content":{author:"P",pages:[{raw:"I dont"}],title:{raw:"Sand"}}},count:1,id:"minecraft:written_book"},components:{"minecraft:item_name":"b"}}',
    ),
    'loot is drawn anew': (4542, "{LootTable:'test:a',LootTableSeed:5L,components:{}}", '{LootTable:"test:a"}'),
    'a text that is no JSON stays': (3578, "{CustomName:'{a'}", '{CustomName:"{a"}'),
  };
  for (final MapEntry<String, (int, String, String)> each in cases.entries) {
    test(each.key, () => expect(upgraded(each.value.$1, each.value.$2), each.value.$3));
  }
}
