"""Developer tool. Tabulate coarse measurements for original HUD diagrams.
Does not export meshes or open .acd files. Uses the plain v5/v6 KN5 node tables.
Textures, indices, skins, animations and material parameters are skipped.
"""
import argparse,csv,math,re,struct
from pathlib import Path
from statistics import median

IDENTITY=(1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.)
def compose(a,b):
    if a==IDENTITY:return b
    if b==IDENTITY:return a
    return tuple(sum(a[4*i+k]*b[4*k+j] for k in range(4)) for i in range(4) for j in range(4))

def quantile(array,f):
    a=sorted(array)
    return a[int((len(a)-1)*f)]


ROOT=Path(__file__).resolve().parents[1]

class Survey:
    def __init__(self,src,*,wheel_stats=False):
        self.src=src
        self.wheel_points={} if wheel_stats else None
        self.groups=[]
        self.centres={}
        self.names=[]
        self.budget=0
        with src.open('rb') as self.f:
            if self.f.read(6)!=b'sc6969':raise ValueError('unrecognized file')
            version=self.count(6)
            if version not in (5,6): raise ValueError('unsupported version')
            if version==6:self.skip(4)
            for _ in range(self.count(10000)):
                self.skip(4)
                self.string()
                self.skip(self.count(1<<30))
            for _ in range(self.count(10000)):
                name=self.string()
                self.string()
                self.skip(6)
                for _ in range(self.count(256)):
                    self.string();self.skip(40)
                for _ in range(self.count(256)):
                    self.string();self.skip(4);self.string()
            self.node(IDENTITY,0,True,False)
    def skip(self,n):
        if n:self.f.seek(n,1)
    def count(self,limit):
        n=struct.unpack('<I',self.f.read(4))[0]
        if n>limit:raise ValueError('unexpected field %s at %d in %s'%(n,self.f.tell()-4,self.src.name))
        return n
    def string(self):
        return self.f.read(self.count(4096)).decode('utf8','replace').upper()
    def node(self,m,depth,active,wheel):
        if depth>80:raise ValueError('hierarchy depth')
        kind=self.count(3)
        name=self.string()
        children=self.count(50000)
        on=self.f.read(1)==b'\1'
        active=active and on
        if kind==1:
            transform=struct.unpack('<16f',self.f.read(64))
            m=compose(transform,m)
            if name in {'WHEEL_LF','WHEEL_RF','WHEEL_LR','WHEEL_RR'}:
                self.centres[name[-2:]]=m[12:15]
                wheel=name[-2:]
            if not wheel and name.startswith(('WHEEL_','SUSP_','DISC_','RIM_','TYRE_','BRAKE_','HUB_')):wheel=True
        elif kind in (2,3):
            cast,visible,transparent=self.f.read(3)
            if kind==3:
                for _ in range(self.count(1024)):self.string();self.skip(64)
            n=self.count(1000000)
            interesting=active and visible and kind==2 and not wheel and n>2 and not re.search(
                'SHADOW|COLLIDER|DAMAGE|DIRT_PLANE|MIRROR|SPECCHI|WIPER|DRIVER|GROUND|FLAME|BLUR|DUST|DUMMY',name)
            tyre=self.wheel_points is not None and isinstance(wheel,str) and active and visible and kind==2 and n>2
            if interesting or tyre:
                self.budget+=n
                if self.budget>5000000:raise ValueError('unreasonable size')
                # Only retain physical positions until the few scalar dimensions are measured.
                data=self.f.read(n*44)
                if len(data)!=n*44:raise EOFError('incomplete node')
                values=struct.iter_unpack('<3f32x',data)
                # Cap sampling frequency on dense components, retaining extent and axle landmarks.
                if n>15000:
                    import itertools
                    values=itertools.islice(values,0,None,math.ceil(n/15000))
                if m!=IDENTITY:
                    a,b,c,_,d,e,f,_,g,h,i,_,u,v,w,_=m
                    values=((x*a+y*d+z*g+u,x*b+y*e+z*h+v,x*c+y*f+z*i+w) for x,y,z in values)
                pts=[(abs(x),y,z) for x,y,z in values if -1.45<x<1.45 and -3.95<z<3.95 and -1.5<y<2.5]
                if pts:
                    if tyre:self.wheel_points.setdefault(wheel,[]).extend(pts)
                    else:self.groups.append(pts);self.names.append(name)
            else:self.skip(n*(44 if kind==2 else 76))
            self.skip(2*self.count(10000000))
            self.skip(33 if kind==2 else 16)
        else:raise ValueError('unexpected node')
        for _ in range(children):self.node(m,depth+1,active,wheel)

def model(folder):
    paths=[p for p in folder.glob('*.kn5') if p.name.lower()!='collider.kn5' and p.stat().st_size>100000]
    return max(paths,key=lambda p:p.stat().st_size) if paths else None

def clip(v,low,high):
    return min(max(v,low),high)

def style(name,profile):
    if 'kart' in name:return 'kart'
    if profile=='F1' or name.startswith(('dallara','tatuus','lotus_exos')):
        if name.startswith('f1_2020'):return 'halo'
        if any(x in name for x in ('lotus_25','lotus_49','250f','312_67')):return 'cigar'
        if name in ('ks_lotus_72d','lotus_98t','ferrari_312t'):return 'classic'
        return 'formula'
    if any(x in name for x in ('917_30','908_lh','718_spyder_rs','caterham','3_eleven','2_eleven','ktm_xbow')):return 'barchetta'
    if any(x in name for x in ('porsche_919','audi_r18','toyota_ts040','mazda_787','mercedes_c9','962c','praga','917_k','scg003','porsche_911_gt1')):return 'prototype'
    if any(x in name for x in ('abarth','giulietta','civic','golf','cupra','308_tcr','i30','a1s1','mito','cayenne','macan','levante')):return 'hatch'
    if 'gt3' not in name and any(x in name for x in ('s2000','cobra_427','mx5','miata','718_boxster','bmw_z4_drift','ferrari_330_p4','bmw_z4_s1','bmw_z4')):return 'roadster'
    if any(x in name for x in ('tcr','e30','e92','1m','m4','m235','quattroporte','panamera','giulia','155_v6','evo_iii','escort','190_evo','skyline')):return 'sedan'
    return 'coupe'

STATIONS=(.008,.042,.11,.20,.29,.385,.47,.555,.635,.72,.81,.90,.963,.993)

def measure(folder,profile):
    path=model(folder)
    if not path:return
    a=Survey(path)
    kind=style(folder.name,profile)
    openwheel=kind in ('formula','classic','halo','cigar','kart')
    pos=a.centres
    lf=pos.get('LF') or pos['RF']
    lr=pos.get('LR') or pos['RR']
    base=lf[2]-lr[2]
    pts=[p for group in a.groups for p in group]
    nose=max(p[2] for p in pts)
    tail=min(p[2] for p in pts)
    length=nose-tail
    front=(nose-lf[2])/length
    rear=(nose-lr[2])/length
    if not .9<length<6.8 or not .35<rear-front<.82 or not -.02<front<.4 or not .56<rear<1.02:
        raise ValueError('Body dimensions '+str((length,front,rear,base)))
    roof=[]
    surfaces=[]
    bins=[[] for _ in STATIONS]
    import bisect
    limits=[(l+r)/2 for l,r in zip(STATIONS,STATIONS[1:])]
    for x,h,z in pts:
        y=(nose-z)/length
        bins[bisect.bisect(limits,y)].append(x)
        if 0.22<y<0.865 and x<0.74:roof.append((h,x,y))
        surfaces.append((y,x,h))
    shape=[quantile(row,0.982) if row else 0 for row in bins]
    # Body width deliberately excludes isolated mirror / antenna geometry.
    edge=max(quantile(shape[2:-2],.85),max(abs(lf[0]),abs(lr[0]))+(.15 if openwheel else .095))
    if openwheel:edge=max(edge,max(shape))
    edge=min(edge,1.22)
    roofH=quantile((p[0] for p in roof),.993)
    high=[(y,x) for h,x,y in roof if h>=roofH-max(.055,abs(roofH)*.08)]
    roofA=clip(quantile([y for y,x in high],.045),.27,.64)
    roofB=clip(quantile([y for y,x in high],.955),roofA+.035,.85)
    roofW=clip(quantile([x for y,x in high],.98)/edge,.22,.86)
    # Approximate separate tail plane by its width above the deck.
    wing=0
    for y,x,h in surfaces:
        if y>.858 and h>roofH*.77 and x>edge*.68:wing=max(x/edge,wing)
    if kind in ('hatch','sedan','coupe','roadster') and not any(x in folder.name for x in
         ('tcr','gt2','gt3','gte','gtc','gt4','dtm','rsr','evo','drift','grp','s1','190','wing','p1_gtr','f40','458_s3','cup','vln','clubsport','countach','gtr','155','787','quattro_rally','fxx','962','599','zonda','racing','_rs','r34','ae86_tuned','supra','huayra_bc','gt1','praga','gtx','lm','_st','exige','rx7_tuned')):
        wing=0
    if not openwheel:
        # A reference sketch is symmetric. Smooth narrow slices around door seams.
        smooth=[]
        for j,x in enumerate(shape):
            line=shape[max(0,j-1):j+2]
            y=(x+median(line))*0.5
            if 2<=j<=11:y=clip(y,edge*(.74 if kind=='barchetta' else .83),edge*1.015)
            if j in (0,13):y=clip(y,edge*.34,edge*.9)
            smooth.append(y)
        shape=smooth
    # Landmarks distinguish a short hatch, long bonnet, recessed glass and wide
    # lamps even where the two bodies have almost the same nominal footprint.
    frontL=[];backL=[];glass=[];planes=[];bonnet=[]
    for tag,pts in zip(a.names,a.groups):
        if any(x in tag for x in ('DIAL','DISPLAY','GLOW','BEAM','COCKPIT','INSTRUMENT','SPEEDO','TACHO','LED_RPM','SHIFT')):continue
        if re.search('FANA|LAMP|HEADL|TAILL|LUCE|LIGHT|FAR[OI]|FENDIN|BRAKEL|LUC[EI]_',tag):
            for x,h,z in pts:
                rel=(nose-z)/length
                if x<.28*edge or h<.2:continue
                if .004<rel<.225:frontL.append((x/edge,rel))
                if .81<rel<.998:backL.append((x/edge,rel))
        if re.search('WINDOW|WINDS|GLASS|VETR|CRISTALL|PARABR|LUNOT',tag):
            glass.extend((nose-z)/length for x,h,z in pts if .245<(nose-z)/length<.91 and h>roofH*.6 and x<edge*.60)
        if re.search('HOOD|COFA|BONNET',tag):
            bonnet.extend((nose-z)/length for x,h,z in pts if .07<(nose-z)/length<.64 and x<edge*.51)
        if re.search('WING|SPOIL|ALETTONE',tag):
            planes.extend(x/edge for x,h,z in pts if .795<(nose-z)/length<1 and h>roofH*.54)
    def lamp(group):
        if len(group)<7:return [0,0,0,0]
        xx=[p[0] for p in group];zz=[p[1] for p in group]
        return [quantile(xx,.025),min(1,quantile(xx,.975)),quantile(zz,.035),quantile(zz,.965)]
    shade=[quantile(glass,.028),quantile(glass,.976)] if len(glass)>25 else [0,0]
    hood=quantile(bonnet,.977) if len(bonnet)>30 else 0
    if len(planes)>15:wing=max(wing,quantile(planes,.972))
    details=lamp(frontL)+lamp(backL)+shade+[hood]
    return [kind,length,edge*2,front,rear,abs(lf[0])/edge,abs(lr[0])/edge,roofA,roofB,roofW,min(1,wing)]+[clip(x/edge,.1,1) for x in shape]+details

def write(rows,aliases,garage):
    cols=['id','reference','kind','length_m','width_m','front','rear','trackF','trackR','roofA','roofB','roofW','wing']+['line%03d'%round(1000*y) for y in STATIONS]+['headMin','headMax','headFrom','headTo','rearMin','rearMax','rearFrom','rearTo','glassFrom','glassTo','hoodEnd']
    with (ROOT/'docs/silhouettes.csv').open('w',encoding='utf8',newline='') as fp:
        w=csv.writer(fp)
        w.writerow(cols)
        src=['-- Compact measurements in metres and fractions. See tools/measure.py and docs/silhouettes.csv.',
             '-- style,L,W,front,rear,frontTrack,rearTrack,roofFront,roofRear,roofWidth,wing,14 widths, lamps, glass and hood',
             'return {']
        for name in sorted(garage):
            ref=aliases.get(name,name)
            row=rows[ref]
            values=[row[0]]+[round(x,4) for x in row[1:]]
            w.writerow([name,ref]+values)
            src.append("  ['%s']={%s},"%(name,','.join(repr(x) for x in values)))
        src.append('}')
        (ROOT/'src/CorsaHUD/ch_dimensions.lua').write_text('\n'.join(src)+'\n',encoding='utf8')
    print(len(garage),'keys,',len(rows),'models,',len(aliases),'reference bodies')

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('cars',type=Path)
    args=ap.parse_args()
    with (ROOT/'docs/garage.csv').open(encoding='utf-8-sig') as fp:
        garage={r['id']:r['profile'] for r in csv.DictReader(fp)}
    rows={};missing=[]
    for name,profile in garage.items():
        try:
            row=measure(args.cars/name,profile)
            if row:rows[name]=row
        except (ValueError,KeyError,struct.error,EOFError) as e:print(name,e)
        if name not in rows:missing.append(name)
    aliases={k:'ks_ferrari_488_gt3' for k in missing if k in ('ks_ferrari_488_challenge_evo','ks_ferrari_488_gt3_2020')}
    if set(missing)-set(aliases):raise SystemExit('No data for '+','.join(missing))
    write(rows,aliases,garage)
if __name__=='__main__':main()
