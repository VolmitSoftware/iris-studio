part of 'studio.dart';

typedef _FieldArea = ({int x,int z,double span});
typedef _Coordinate = ({double x,double z});

/// Text under the pointer. It changes far more often than anything around it.
class _Readout {
  String text = '';
  void Function()? _changed;

  /// False for the first text, when the parent still has to add the label.
  bool show(String next) {
    if (next == text) return true;
    final bool first = text.isEmpty;
    text = next;
    _changed?.call();
    return !first || _changed != null;
  }
}

class _ReadoutLabel extends StatefulWidget {
  final _Readout readout;
  final Widget Function(String text) builder;
  const _ReadoutLabel(this.readout, this.builder);
  @override
  State<_ReadoutLabel> createState() => _ReadoutLabelState();
}

class _ReadoutLabelState extends State<_ReadoutLabel> {
  void refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.readout._changed = refresh;
  }

  @override
  void didUpdateWidget(_ReadoutLabel old) {
    super.didUpdateWidget(old);
    if (old.readout == widget.readout) return;
    old.readout._changed = null;
    widget.readout._changed = refresh;
  }

  @override
  void dispose() {
    if (widget.readout._changed == refresh) widget.readout._changed = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(widget.readout.text);
}

/// Moves a field from outside, while it is on the screen.
class _FieldHandle {
  void Function(double x, double y)? pan;
}

/// Move the current sample under the cursor immediately. Only commit the
/// camera to the sampling code after motion settles. The image, grid, cursor
/// and selection share one world-to-screen transform, including on resize.
class _FieldView extends StatefulWidget {
  final Raster image;
  final String name;
  final double width,height,minSpan,maxSpan,overscan;
  final _FieldArea area;
  final void Function(_FieldArea) sample;
  final void Function(_Coordinate)? pick,hover;
  final void Function(MapBounds?)? select;
  final MapBounds? selection;
  final int size;
  final bool grid;
  final _FieldHandle? handle;
  const _FieldView(this.image,this.name,this.width,this.height,this.area,this.sample,{
    this.pick,this.hover,this.select,this.selection,this.grid=false,this.size=512,
    this.minSpan=4,this.maxSpan=65536,this.overscan=1,this.handle,super.key,
  });
  @override
  State<_FieldView> createState()=>_FieldViewState();
}

class _FieldViewState extends State<_FieldView>{
  Timer? timer;
  double dx=0,dy=0,zoom=1;

  /// Where the pointer rests, and the pause until it is read again.
  (double,double)? pointer;
  Timer? reading;
  _Coordinate? start,end;

  /// The areas that the sampling code still draws, and whether the camera moved since the last one.
  final List<_FieldArea> sent=[];
  bool moved=false;
  double get side=>math.max(widget.width,widget.height)*widget.overscan;
  double get unit=>side*zoom/widget.area.span;
  _Coordinate world(double x,double y)=>(
    x:widget.area.x+(x-widget.width/2-dx)/unit,
    z:widget.area.z+(y-widget.height/2-dy)/unit,
  );

  @override
  void initState(){
    super.initState();
    widget.handle?.pan=pan;
  }

  @override
  void didUpdateWidget(_FieldView previous){
    super.didUpdateWidget(previous);
    if(!identical(widget.image,previous.image)) {
      reading?.cancel();
      reading=Timer(Duration.zero,read);
    }
    if(widget.area==previous.area && widget.name==previous.name) return;
    start=end=null;
    final arrived=widget.name==previous.name ? sent.indexOf(widget.area) : -1;
    if(arrived>=0) sent.removeRange(0,arrived+1);
    // The hand is already further, so the new sample moves to its place under the same camera.
    if(arrived>=0 && (moved || sent.isNotEmpty)){
      final unit=side*zoom/previous.area.span;
      dx+=(widget.area.x-previous.area.x)*unit;
      dy+=(widget.area.z-previous.area.z)*unit;
      zoom*=widget.area.span/previous.area.span;
      return;
    }
    timer?.cancel();
    rest();
  }

  /// The camera of the sample that is on the screen.
  void rest(){
    sent.clear();
    moved=false;
    dx=dy=0;
    zoom=1;
  }

  void hover(double x,double y){
    pointer=(x,y);
    if(reading?.isActive!=true) read();
  }

  /// The sample can change under a pointer at rest, and a fast one is read once per pause.
  void read(){
    final (double,double)? spot=pointer;
    if(spot==null) return;
    widget.hover?.call(cell(spot.$1,spot.$2));
    reading=Timer(const Duration(milliseconds:64),(){
      if(pointer!=spot) read();
    });
  }

  @override
  void dispose(){
    timer?.cancel();
    reading?.cancel();
    if(widget.handle?.pan==pan) widget.handle!.pan=null;
    super.dispose();
  }

  void schedule(){
    moved=true;
    timer?.cancel();
    timer=Timer(const Duration(milliseconds:105),(){
      final center=world(widget.width/2,widget.height/2);
      final target=(x:center.x.round().clamp(-30000000,30000000),
        z:center.z.round().clamp(-30000000,30000000),
        span:(widget.area.span/zoom).clamp(widget.minSpan,widget.maxSpan));
      moved=false;
      if(target!=widget.area) {
        sent.add(target);
        widget.sample(target);
        return;
      }
      if(sent.isNotEmpty) widget.sample(target);
      setState(rest);
    });
  }

  void pan(double x,double y){
    setState((){dx+=x;dy+=y;});
    schedule();
  }

  void wheel(double x,double y,double delta){
    final scale=(zoom*math.exp(-delta/460)).clamp(
        widget.area.span/widget.maxSpan,widget.area.span/widget.minSpan);
    final k=scale/zoom;
    if(k==1) return;
    setState((){
      dx+=(x-widget.width/2-dx)*(1-k);
      dy+=(y-widget.height/2-dy)*(1-k);
      zoom=scale;
    });
    schedule();
  }

  _Coordinate cell(double x,double y){
    final p=world(x,y);
    return (
      x:((.5+(p.x-widget.area.x)/widget.area.span)*widget.size).clamp(0.0,widget.size.toDouble()),
      z:((.5+(p.z-widget.area.z)/widget.area.span)*widget.size).clamp(0.0,widget.size.toDouble()),
    );
  }
  MapBounds? box(){
    final a=start,b=end;
    if(a==null || b==null) return widget.selection;
    final x0=math.min(a.x,b.x).floor(),z0=math.min(a.z,b.z).floor();
    final x1=math.max(a.x,b.x).ceil(),z1=math.max(a.z,b.z).ceil();
    return x1>x0 && z1>z0 ? MapBounds(x0,z0,x1,z1) : null;
  }

  Iterable<Widget> lines(double x,double y) sync* {
    final step=unit>1/.55 ? 16 : unit<1/12 ? 2048 : 512;
    final spacing=step*unit;
    for(double u=(x-widget.area.x*unit)%spacing;u<widget.width;u+=spacing) {
      yield Positioned(left:u,top:0,bottom:0,width:1,child:Container(color:const Color(0x600f1620)));
    }
    for(double v=(y-widget.area.z*unit)%spacing;v<widget.height;v+=spacing) {
      yield Positioned(top:v,left:0,right:0,height:1,child:Container(color:const Color(0x600f1620)));
    }
  }

  @override
  Widget build(BuildContext context){
    final w=widget.width,h=widget.height;
    final cx=w/2+dx,cy=h/2+dy,px=side*zoom,scale=px/widget.size;
    final left=cx-px/2,top=cy-px/2;
    final selecting=widget.select!=null;
    return previewCanvas(widget.name, SizedBox(width:w,height:h,child:Stack(clipOverflow:true,children:[
      SizedBox(width:w,height:h),
      Positioned(left:left,top:top,width:px,height:px,child:
        picture(widget.image,width:px,height:px,alt:'${widget.name} field',live:true)),
      Positioned.fill(child:Stack(children:[
      SizedBox(width:w,height:h),
      if(widget.grid) ...lines(cx,cy),
      if(box() case final r?) Positioned(
        left:left+r.x0*scale,top:top+r.z0*scale,
        width:math.max(2,(r.x1-r.x0)*scale),height:math.max(2,(r.z1-r.z0)*scale),
        child:Container(decoration:BoxDecoration(color:const Color(0x353574f0),
          border:Border.all(color:const Color(0xffdceaff),width:1.5)))),
      ])),
      Positioned.fill(child:Surface(null,w,h,widget.name,
        pick:(x,y)=>widget.pick?.call(cell(x,y)),
        hover:widget.hover==null ? null : hover,
        wheelAt:wheel,pan:pan,
        clearSelection:selecting ? () {
          setState((){start=end=null;});
          widget.select!(null);
        } : null,
        dragStart:(x,y){
          start=selecting ? cell(x,y) : (x:x,z:y);
        },
        dragUpdate:(x,y){
          if(start==null) return;
          if(selecting){
            setState(()=>end=cell(x,y));
          }else{
            pan(x-start!.x,y-start!.z);
            start=(x:x,z:y);
          }
        },
        dragEnd:(cancelled){
          final selected=box();
          final commit=selecting && !cancelled && start!=null && end!=null && selected!=null;
          setState((){start=end=null;});
          if(commit) widget.select!(selected);
        },
      ).widget()),
    ])));
  }
}
