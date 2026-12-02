"""Continuous field-service glove. Blender +Y is distal, +Z dorsal. Measurements in mm.
The old control hierarchy is retained so virtual contacts and individual finger animation share
one datum. The shell is fused before rigging. Each joint blends over a finite length of fabric.
"""
import math
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix

DIGITS = (
    ('Index', -28.7,78.5,1.2,5, [36,23,19],8.8),
    ('Middle', -9.3,83,.3,1.5, [40,26,20],9.0),
    ('Ring', 10,81,0,-3,[37,24,19],8.45),
    ('Little', 28.1,74.4,-1,-9,[29,19,16],7.4),
    ('Thumb',-29.5,36.3,-2,51,[26,25,20],9.5),
)
BONE_WRIST = 'Wrist'


def make_glove(side, collection, root):
    prefix = 'service_glove_' + side.lower() + '__'
    sign = 1 if side == 'R' else -1
    root['handedness'] = 'right' if sign == 1 else 'left'
    root['basis'] = 'Godot -Z distal, +Y dorsal; right thumb -X.'
    vertices, faces = [], []
    chains = []
    bones = {}

    def marker(suffix, parent, offset):
        ob = bpy.data.objects.new(prefix+suffix, None)
        collection.objects.link(ob); ob.parent = parent; ob.location = Vector(offset)*.001
        ob.empty_display_size = .003
        return ob

    def sew(rings):
        start = len(vertices)
        count = len(rings[0])
        for ring in rings:
            vertices.extend(ring)
        faces.append(tuple(start + j for j in range(count)))
        for k in range(len(rings) - 1):
            for j in range(count):
                a = start + k * count + j
                b = start + k * count + (j + 1) % count
                faces.append((a, b, b + count, a + count))
        faces.append(tuple(start + (len(rings) - 1) * count + j for j in range(count)))

    def power(v, exponent):
        return math.copysign(abs(v) ** exponent, v)

    circle = [(math.cos(math.tau*j/48), math.sin(math.tau*j/48)) for j in range(48)]

    def palm_sections(rows, exponent=.82, sculpt_palm=False):
        rings = []
        for y, x, z, w, h in rows:
            ring = []
            for cos, sin in circle:
                xx = x + w * power(cos, exponent)
                zz = z + h * power(sin, exponent)
                yy = y
                if sculpt_palm:
                    # The elastic opening sits obliquely across the forearm. Its
                    # folded lip turns into the lining several millimetres inside.
                    cuff = min(1.0, max(0.0, -y / 14))
                    yy -= cuff * (.14*xx + 2.2*sin + 1.4*cos*sin)
                    palm = math.exp(-((y-46)/29)**2)
                    zz += palm * (4.2*max(0,-sin)**2 - .068*xx*max(0,sin))
                    # The cloth bridges the metacarpals. Under it, four shallow
                    # ridges feather into one crown across the width of the palm.
                    dorsal = max(0, sin)
                    crown = math.exp(-((y-71)/22)**2)
                    zz += dorsal*crown*(1.35 + .68*math.cos((xx+10)*math.tau/20))
                    # Low, broad extensor contours converge at the narrow wrist.
                    fan = .52 + .48*min(1, max(0, y/76))
                    tendons = sum(math.exp(-((xx/fan-ray)/7.6)**2) for ray in (-28.7,-9.3,10,28.1))
                    zz += dorsal**1.3 * 1.4 * math.exp(-((y-48)/25)**2) * tendons
                    # Form both eminences directly on the palmar vault. Their broad
                    # shoulders blend continuously into the centre instead of meeting
                    # the palm as separate thin pieces with a sharp intersection.
                    thenar = math.exp(-((xx + 13 + .34*(y-15))/15.2)**2 - ((y-36)/28)**2)
                    hypothenar = math.exp(-((xx - 16 - .16*(y-20))/14.8)**2 - ((y-41)/31)**2)
                    pads = 2.7*math.exp(-((y-75+.09*xx)/10)**2) * math.exp(-(xx/34)**4)
                    zz -= max(0,-sin)**.65 * (9.2*thenar + 7.5*hypothenar + pads)
                ring.append(Vector((sign*xx, yy, zz)))
            rings.append(ring)
        sew(rings)

    # The folded cuff edge stands slightly proud of the wrist. The radial palm edge
    # rises into the thumb saddle while the ulnar edge flares toward the little MCP.
    palm_sections([(-35.6,-1,.6,6.5,3.85),(-35.5,-1,.6,12.3,6.25),
        (-35.05,-1,.65,15.8,7.95),(-33.7,-1,.65,17.7,9.15),(-30.6,-1,.7,18.8,10.0),
        (-27.7,-1,.7,19.6,10.45),(-26.6,-1,.8,20.45,10.85),
        (-28.7,-.9,.85,21.6,11.15),(-31.4,-.85,.9,22.9,11.9),(-32.2,-.85,.9,24.65,13.1),
        (-31.25,-.85,.9,25.65,13.8),(-29.05,-.9,.9,25.75,13.85),(-26.3,-1,.9,24.95,13.2),
        (-22,-1,.8,24.65,12.8),(-11,-1,.7,23.45,12.1),(-2,-1,.5,23.8,11.8),
        (8,-1,.5,25.7,11.8),(22,-1,1,30.1,12.4),(39,-.3,1,33.7,12.1),
        (55,.5,1,36.8,11.3),(66,0,1.0,38.6,10.65),(73,-.7,1.15,38.2,10.15),
        (79,-1.8,1.25,35.6,9.05),(84,-3.5,1.0,29.5,7.65),
        (88,-6.2,.65,20.4,5.45),(90,-8,.3,10.4,3.2)], .76, True)
    # Thumb saddle turns into the radial edge of the palm before the CMC joint.
    palm_sections([(37,-26,-2.5,8,5),(46,-31,-3.2,12.1,7.4),(55,-36,-3.6,13.6,7.2),
        (64,-37,-2.7,10.7,5.5),(72,-35,-1.8,8,4.9),(80,-31,.1,5.9,4.0)])
    # The dorsal interdigital meet lies proximal to the padded palm-side web.
    for yweb, xweb in ((91,-19), (93,.1), (87,19.3)):
        palm_sections([(yweb-16,xweb,.4,11.8,7.9),(yweb-9,xweb,0,10.2,7.1),
            (yweb-4,xweb,-.65,7.9,5.45),(yweb-1.9,xweb,-1.45,5.5,3.8),
            (yweb,xweb,-2.4,3.1,2.25)], .93)

    for digit,x,y,z,yaw,lengths,radius in DIGITS:
        tags = ('CMC','MCP','IP') if digit == 'Thumb' else ('MCP','PIP','DIP')
        parent=root; frames=[]; names=[]; local=Matrix.Identity(4)
        for k,tag in enumerate(tags):
            label=digit+'_'+tag; names.append(label)
            offset=(x*sign,y,z) if k==0 else (0,lengths[k-1],0)
            control=marker(label,parent,offset); control['joint']=tag;control['finger']=digit
            pitch = (-10 if digit=='Thumb' else -3) if k==0 else -4
            turn = yaw if k==0 else (-10 if digit=='Thumb' else 0)
            control.rotation_euler=(math.radians(pitch),0,math.radians(sign*turn))
            local = local @ Matrix.Translation(Vector(offset)) @ control.rotation_euler.to_matrix().to_4x4()
            frames.append(local.copy()); bones[label]=local.translation.copy(); parent=control
        marker(digit+'_tip', parent, (0,lengths[-1],0))
        tip=frames[-1] @ Vector((0,lengths[-1],0)); points=[f.translation.copy() for f in frames]+[tip]
        chains.append((digit,names,points,lengths,radius))
        # Each station has independent half breadth, dorsal height and pulp depth
        # as fractions of the digit radius. Straight-sided phalanges meet broad,
        # low transverse knuckles. The flat palm-side toe rolls up into the tip.
        profiles = (
            [(-.33,.97,.79,.77),(-.12,1.06,1.01,.84),(0,1.07,1.045,.80),
             (.13,1.035,.993,.80),(.25,1.0,.94,.85),(.39,.967,.90,.86),
             (.64,.922,.84,.76),(.76,.913,.826,.69),(.84,.919,.84,.68),
             (.92,.928,.874,.66)],
            [(0,.93,.889,.61),(.11,.914,.865,.67),(.23,.885,.822,.74),
             (.37,.86,.795,.77),(.61,.823,.75,.69),(.75,.807,.725,.62),
             (.86,.807,.734,.61),(.94,.814,.76,.59)],
            # The terminal pads carry the precision contacts. Their section and
            # eccentricity match the fitted envelope used by both input adapters.
            [(0,.849,.811,.52),(.12,.84,.81,.61),(.24,.795,.74,.69),
             (.43,.78,.715,.70),(.65,.76,.69,.665),(.77,.73,.64,.61),
             (.865,.66,.55,.55),(.935,.55,.41,.455),(.983,.375,.25,.27),
             (1.012,.14,.10,.095)]
        )
        rings = []
        for k, stations in enumerate(profiles):
            for t, breadth, back, pulp in stations:
                ring = []
                contact = min(1.0, max(0.0, t/.22)) if k == 2 else 0.0
                contact = contact*contact*(3-2*contact)
                for cos, sin in circle:
                    lateral = power(cos, .88-.19*contact)
                    top = max(0, sin)
                    half_width = radius * breadth
                    # Palmar fingertips have wider, flatter fleshy contact patches.
                    # The dorsal side narrows toward the nail bed and slopes ulnarly.
                    xx = half_width * lateral * (1 - .115*top + .035*max(0,-sin))
                    zz = radius * (back*power(top,.88-.27*contact) - pulp*power(max(0,-sin),.65-.06*contact))
                    zz += radius * (.045+.045*contact) * lateral * top * (-1 if digit=='Thumb' else 1)
                    # Rounded condyles give PIP and DIP two shoulders, separated by
                    # the shallower extensor groove down the middle of the crown.
                    joint = math.exp(-(t/.16)**2)
                    if k < 2:
                        joint += math.exp(-((1-t)/.15)**2)
                    zz += radius * .032 * joint * top * math.exp(-((abs(lateral)-.42)/.44)**2)
                    # The transverse flexion line inclines across the finger. A sloped
                    # end on the distal cap keeps the leading pad against small parts.
                    along = lengths[k]*t + .70*lateral*joint + .75*top*joint
                    if k == 2:
                        along += 1.05*max(0, (t-.55)/.46) * (max(0,-sin)-top) * min(1,breadth/.5)
                    if digit == 'Thumb':
                        # The nail and flattened working face turn slightly inwards.
                        tilt = math.radians(-13 * min(1,max(0,k+t)/1.4))
                        xx,zz = xx*math.cos(tilt)-zz*math.sin(tilt), xx*math.sin(tilt)+zz*math.cos(tilt)
                    ring.append(frames[k] @ Vector((sign*xx, along, zz)))
                rings.append(ring)
        sew(rings)
        if digit != 'Thumb':
            # Four different oblique metacarpal heads, each seated on the palm body.
            # Their long extensor tendons lie below the flesh until near the knuckles.
            crown = {'Index': 11.75, 'Middle': 12.05, 'Ring': 11.35, 'Little': 9.45}[digit]
            w = radius
            palm_sections([(y-30,x*.77,5.0,w*.54,3.8),(y-17,x*.90,crown-5.8,w*1.18,4.9),
                (y-7,x*.97,crown-5.5,w*1.30,5.5),(y-1,x,crown-5.45,w*1.18,5.25),
                (y+6,x,crown-5.70,w*.99,4.7),(y+12,x,crown-6.45,w*.72,3.5)], .95)
    marker('Grip_reference',root,(0,61,-23))

    # Voxel sampling and triangulation take place in the same handed space for
    # both gloves. Reflect the finished shell before computing its bind weights.
    me=bpy.data.meshes.new(prefix+'Glove')
    me.from_pydata([(sign*v.x*.001,v.y*.001,v.z*.001) for v in vertices],[],faces)
    me.update()
    bm=bmesh.new();bm.from_mesh(me);bmesh.ops.recalc_face_normals(bm,faces=bm.faces);bm.to_mesh(me);bm.free()
    body=bpy.data.objects.new(prefix+'Tailored_shell',me);collection.objects.link(body);body.parent=root
    bpy.context.view_layer.objects.active=body;body.select_set(True)
    me.remesh_voxel_size=.0011
    bpy.ops.object.voxel_remesh()
    smooth=body.modifiers.new('Blend webs and tendons','SMOOTH');smooth.factor=.82;smooth.iterations=6
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    # Fine fold across the elastic, and a radial dart that fades into the thumb
    # saddle. The centre of the hand remains one unbroken span of stretch knit.
    for vertex in body.data.vertices:
        xx, yy, zz = (c * 1000 for c in vertex.co)
        dorsal = max(0,vertex.normal.z)**2
        wrist_line = 2.0 - .14*xx + 1.5*math.cos(xx/16)
        dart = xx + 19 + .22*yy + .0023*(yy-25)**2
        dart_envelope = math.exp(-((yy-29)/23)**4)
        seam = .32*math.exp(-((yy-wrist_line)/2)**2) + .36*dart_envelope*math.exp(-(dart/1.6)**2)
        vertex.co.z -= .001 * dorsal * seam
    body.data.update()
    dec=body.modifiers.new('Game triangle budget','DECIMATE');dec.ratio=min(1,14500/(2*len(body.data.polygons)))
    bpy.ops.object.modifier_apply(modifier=dec.name)
    me=body.data
    if side == 'L':
        me.transform(Matrix.Diagonal((-1,1,1,1)))
        me.flip_normals()
    for f in me.polygons:f.use_smooth=True
    me.update()
    coords=np.zeros(len(me.vertices)*3,dtype='f');me.vertices.foreach_get('co',coords);coords=coords.reshape(-1,3)*1000
    n=len(coords);x,y,z=coords.T;x=x*sign

    # Find the owning digit along its *rest* centreline. Across the knuckle the same
    # vertices gradually acquire palm and phalanx weights rather than changing rigid parent.
    distances=[];abscissae=[]
    for digit,names,points,lengths,radius in chains:
        d2=np.full(n,np.inf); along=np.zeros(n);cum=0
        for k,L in enumerate(lengths):
            p,q=np.array(points[k]),np.array(points[k+1]);unit=(q-p)/L;t=(coords-p)@unit
            projected=p+np.clip(t,0,L)[:,None]*unit
            d=np.sum((coords-projected)**2,axis=1);near=d<d2
            along[near]=(cum+t)[near];d2=np.minimum(d,d2);cum+=L
        distances.append(np.sqrt(d2)/radius);abscissae.append(along)
    owner=np.argmin(distances,axis=0)
    def fade(t):
        t=np.clip(t,0,1);return t*t*(3-2*t)
    wrist=body.vertex_groups.new(name=BONE_WRIST)
    for digit,names,points,lengths,radius in chains:
        for name in names:body.vertex_groups.new(name=name)
    along_owned=np.zeros(n)
    all_groups=list(body.vertex_groups); field=np.zeros((n,len(all_groups)))
    for k,(digit,names,points,lengths,radius) in enumerate(chains):
        along=abscissae[k];own=owner==k;along_owned[own]=along[own]
        # Fade out into the palm on the radial side of the thumb web; above the web each digit has its own envelope.
        gate = fade((along+10)/20) * (1-fade((distances[k]-1.32)/(1.55 if digit=='Thumb' else 1.03)))
        envelopes = [gate, fade((along-lengths[0]+6)/12), fade((along-sum(lengths[:2])+4.7)/9.4)]
        envelopes[1]=np.minimum(envelopes[1],envelopes[0]);envelopes[2]=np.minimum(envelopes[2],envelopes[1]);weights=[1-envelopes[0],envelopes[0]-envelopes[1],envelopes[1]-envelopes[2],envelopes[2]]
        for group,ws in zip([wrist]+[body.vertex_groups[name] for name in names],weights):
            field[own,group.index]=ws[own]
    # Diffuse weights along sewn surface edges, not across air between neighbouring fingers.
    # This treats thumb/index webbing as a gradient even when the two controls oppose.
    edges=np.empty(len(me.edges)*2,dtype='i');me.edges.foreach_get('vertices',edges);edges=edges.reshape(-1,2)
    a,b=np.concatenate((edges,edges[:,::-1])).T
    influence=1/np.maximum(.25,np.linalg.norm(coords[a]-coords[b],axis=1))
    degree=np.bincount(a,weights=influence,minlength=n)
    # Keep the bone shafts firm. Extra diffusion belongs in the broad thumb web
    # and MCP skin; on the phalanges only a narrow strip bends over each joint.
    # A thumb rotating in opposition compresses the V-shaped web from both
    # sides. Spread that strain along the sheet back toward the thumb base.
    thumb_web = fade((-x-15)/12) * (1-fade((-x-44)/14)) * fade((y-28)/18) * (1-fade((y-74)/14))
    web_blend = (.75*np.maximum(1-fade((along_owned-4)/16),thumb_web))[:,None]
    for step in range(105):
        blend = .55 if step < 3 else web_blend if step < 22 else (.75*thumb_web)[:,None]
        adjacent=np.column_stack([np.bincount(a,weights=influence*field[b,j],minlength=n) for j in range(field.shape[1])])
        field=(1-blend)*field+blend*adjacent/degree[:,None]
    # The rubber on the inside of a bent joint needs more compression length than
    # the outer knuckle. Widen only that surface of the two interphalangeal folds.
    for digit,names,points,lengths,radius in chains:
        if digit == 'Thumb':
            continue
        groups = [body.vertex_groups[name].index for name in names]
        total = field[:,groups].sum(axis=1)
        finger = total > .99
        transitions = []
        for joint,width,extra in ((1,6.0,5.0), (2,4.7,4.0)):
            origin = np.array(points[joint])
            axis = np.array(points[joint+1] - points[joint])/lengths[joint]
            offset = coords[finger] - origin
            half_span = width + extra*fade(-offset[:,2]/5)
            transitions.append(fade(.5 + (offset @ axis)/(2*half_span)))
        pip,dip = transitions
        dip = np.minimum(pip,dip)
        field[np.ix_(finger,groups)] = total[finger,None]*np.column_stack((1-pip,pip-dip,dip))
    for idx,weights in enumerate(field):
        ids=np.argsort(weights)[-4:];ids=ids[weights[ids]>.00001];total=weights[ids].sum()
        for j in ids:all_groups[j].add([idx],float(weights[j]/total),'REPLACE')

    from glove_textile import finish
    finish(me,coords,None,side)

    arm=bpy.data.armatures.new(prefix+'Armature');rig=bpy.data.objects.new(prefix+'Rig',arm);collection.objects.link(rig);rig.parent=root
    bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
    r=arm.edit_bones.new(BONE_WRIST);r.head=(0,0,0);r.tail=(0,.018,0)
    for digit,names,points,lengths,radius in chains:
        prior=r
        for j,name in enumerate(names):
            b=arm.edit_bones.new(name);b.head=points[j]*.001;b.tail=points[j+1]*.001;b.parent=prior;prior=b
    bpy.ops.object.mode_set(mode='OBJECT');body.parent=rig;mod=body.modifiers.new('Glove skin','ARMATURE');mod.object=rig
    # Both palms use the authored brace contact 16.22 mm below the wrist.
    marker('Brace_reference',root,(0,98,-16.22))
    return body


def build_pair():
    base=Path(__file__).resolve().parent
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc=bpy.context.scene;sc.unit_settings.system='METRIC';sc.unit_settings.scale_length=1.0
    for side in ('R','L'):
        slug='service-glove-'+side.lower()
        coll=bpy.data.collections.new(slug);sc.collection.children.link(coll)
        root=bpy.data.objects.new(slug.replace('-','_')+'__ROOT',None);coll.objects.link(root);root['asset_id']=slug
        make_glove(side,coll,root)
        for o in bpy.context.selected_objects:o.select_set(False)
        for o in coll.objects:o.select_set(True)
        bpy.context.view_layer.objects.active=root
        bpy.ops.export_scene.gltf(filepath=str(base/'parts'/(slug+'.glb')),export_format='GLB',use_selection=True,export_yup=True,export_extras=True,export_animations=False,export_skins=True,export_vertex_color='MATERIAL',export_cameras=False,export_lights=False)
    for side,d in [('r',.1),('l',-.1)]:bpy.data.objects['service_glove_'+side+'__ROOT'].location.x=d
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'service-gloves.blend'),compress=True)


if __name__=='__main__':
    import sys
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    sys.dont_write_bytecode=True
    build_pair()
