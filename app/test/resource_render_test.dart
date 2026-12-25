import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'drawn.dart';
import 'smooth_iris.dart';

Future<void> main() async {
  final atlas=await repositoryAtlas('..');
  final PackNoise noise = smoothNoise();
  final schemas=Schemas(repositoryBundle('..', 'iris/editor'));
  final world=(Creation(Foundation.overworld)..name='Hills'..key='hills'
    ..trees=true..flowers=true..spawns=true..caves=true..landShare=1..template='Hamlet').build();
  final pack=world
      .write('objects/stone.iob',encodeFixedObject(1,1,1,<Voxel>[(x:0,y:0,z:0,block:'minecraft:stone')]))
      .write('doors/stone.json',{'doors':[{'side':'SOUTH','width':1,'height':1}]})
      .write('expressions/waves.json',{'expression':'0.5+sin(x/37)*cos(y/42)*0.5'})
      .write('blocks/flower.json',{'block':'minecraft:poppy'})
      .write('markers/night.json',{'spawners':['night']})
      .write('images/map.png',im.encodePng(im.Image(width:4,height:4,numChannels:3)
        ..setPixelRgb(1,1,250,182,41)))
      .write('image-maps/sample.json',{'type':'RGB_HEIGHT','source':'map','outOfBounds':'MIRROR'})
      .write('mods/rock.json',{'blockReplacers':[{
        'find':[{'block':'stone'}],
        'replace':{'palette':[{'block':'sandstone'}]},
      }]});
  final LocalSketches sketches=smoothSketches();
  Future<ResourceImage> render(Pack p, String file)=>ResourceRenderer(p,atlas,sketches,1337,small:true).render(file).result;
  for(final type in [...schemas.types,'objects','images']) {
    test('renders $type from an unexported draft',() async {
      final key=pack.files.keys.firstWhere((k)=>k.startsWith('$type/'));
      final preview=await render(pack,key);
      final image=im.decodePng(preview.image.png())!;
      expect(image.any((p)=>p.a!=0),isTrue,reason:key);
      expect(preview.title,isNot('Settings'),reason:key);
    });
  }
  test('crops are registered to the same projected model and support cancellation',() async {
    final scene=(await render(pack,'biomes/starter.json')).scene!;
    final full=scene.overview(8);
    final crop=RegionCrop(scene.width~/2-6,scene.height~/2-6,12,12,8);
    final patch=(await scene.detail(crop,()=>true))!;
    for(int i=0;i<patch.height;i++) {
      final offset=(crop.top*8+i)*full.width + crop.left*8;
      expect(patch.rgba.sublist(i*patch.width,(i+1)*patch.width),
          full.rgba.sublist(offset,offset+patch.width));
    }
    expect(await scene.detail(crop,()=>false),isNull);
    final im.Image dense=atlas.render('oak_leaves',const {},4).image;
    expect(dense.width,272);
    expect(dense.any((p)=>p.a==0),isTrue);
    final im.Image edge=atlas.render('stone',const {},4).image;
    expect(edge.getPixel(135,8).a,255);
    expect(edge.getPixel(132,8).a,0);
  });
  test('linked edits change the image, missing models report the broken link',() async {
    const key='biomes/starter.json';
    final before=(await render(pack,key)).image.png();
    final next=pack.write(key,{'layers':[{'palette':[{'block':'sand'}]}]});
    expect((await render(next,key)).image.png(),isNot(equals(before)));
    const missing='structures/missing.json';
    await expectLater(render(pack.write(missing,{'layout':{'site':{'center':[{'place':['missing']}]}}}),missing),throwsFormatException);
  });
  test('blocks without an image are drawn plain in every preview', () async {
    final Json modded = <String, dynamic>{
      'palette': <Json>[<String, dynamic>{'block': 'create:cogwheel', 'data': <String, String>{'axis': 'x'}}],
    };
    final Pack draft = world
        .write('biomes/gears.json', <String, dynamic>{'layers': <Json>[modded]})
        .write('blocks/gear.json', <String, dynamic>{'block': 'create:cogwheel[axis=x]'});
    for (final String key in <String>['biomes/gears.json', 'blocks/gear.json']) {
      final ResourceImage preview = await render(draft, key);
      expect(im.decodePng(preview.image.png())!.any((im.Pixel p) => p.a != 0), isTrue, reason: key);
    }
    final Pack focused = terrainSource(draft, 'biomes/gears.json');
    final RegionVolume area =
        await estimateRegion((pack: focused, seed: 12, x: 0, z: 0), () => true, noise: smoothNoise());
    expect(area.palette, contains(startsWith('create:cogwheel')));
    expect(RegionOrbit(area.renderer(atlas)).render().rgba.any((int v) => v != 0), isTrue);
    await expectLater(render(draft.write('blocks/typo.json', <String, dynamic>{'block': 'minecraft:stoen'}), 'blocks/typo.json'), throwsFormatException);
  });
  test('metadata is hidden from navigation and retained in the archive',(){
    final hidden=['README.md','IrisDimensions-license.md','Schema.json','foo.code-workspace',
      '.idea/a.xml','.github/ci.yml','.iris/b.json','.DS_Store','.gitignore','biomes/.DS_Store'];
    final input=Pack(pack.key,{...pack.files,for(final name in hidden) name:encodeDocument({})});
    final index=PackInspector(schemas).index(input);
    expect(index.visibleFiles,unorderedEquals(pack.files.keys));
    expect(Pack.unzip(input.zip()).files.keys,containsAll(hidden));
  });
  test('palette sketches include interior layers and their bottom faces', () {
    final sample = PaletteSample(pack, [
      {'palette': [{'block': 'snow_block'}]},
      {'palette': [{'block': 'stone'}], 'minHeight': 3, 'maxHeight': 3},
    ], 1, smoothNoise());
    final volume = RegionVolume.model(sample.model);
    expect(sample.model.voxels.length, 22 * 14 * 4);
    for (int y = -3; y < 0; y++) {
      expect(volume.block(11, 11, y), endsWith('stone'));
    }
    expect(volume.block(11, 11, 0), endsWith('snow_block'));
  });
  test('the biome region targets an unassigned biome without modifying the draft', () async {
    const file = 'biomes/unused/bright.json';
    final sample = world.write(file, {
      'layers': [{'palette': [{'block': 'gold_block'}]}],
    });
    final focused = terrainSource(sample, file);
    expect(focused.read(focused.dimension)['focus'], 'unused/bright');
    expect(sample.read(sample.dimension).containsKey('focus'), isFalse);
    for (final name in sample.files.keys.where((f) => f != sample.dimension)) {
      expect(focused.files[name], same(sample.files[name]));
    }
    final area = await estimateRegion((pack: focused, seed: 12, x: 0, z: 0), () => true, noise: smoothNoise());
    expect(area.width, 512);
    for (final x in [0, 255, 511]) {
      for (final z in [0, 255, 511]) {
        expect([for (int y = 0; y < area.height; y++) area.block(x,z,area.floor+y)],
            contains(endsWith('gold_block')));
      }
    }
  });
  test('MCA sketch samples placements, cave openings and every chunk offline',() async {
    final area=await estimateRegion((pack:world,seed:1337,x:-32,z:0),()=>true,noise:noise);
    expect(area.width,512);
    expect(area.regionX,-1);
    expect(area.palette.any((key)=>key.contains('oak_leaves')),isTrue);
    bool caves=false, trees=false;
    for(int x=0;x<512;x+=4) {
      for(int z=0;z<512;z+=4) {
        if(area.block(x,z,-10).endsWith('air')) caves=true;
        if(!trees) {
          for(int y=64;y<120;y++) {
            if(area.block(x,z,y).contains('oak_leaves')) trees=true;
          }
        }
      }
    }
    expect(caves,isTrue);
    expect(trees,isTrue);
  });
}
