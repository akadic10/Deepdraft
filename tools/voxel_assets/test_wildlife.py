"""Complete species, sex and look parts, rigid segment contacts, accepted deer anchors and the cat's looks."""
import unittest
from common import read_json,linear,Voxels
from wildlife import assets
from coverage import expected_paths
from solid_shapes import solid
import hearthblock


class WildlifeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.parts={p:parts for p,parts,_ in assets()}

    def test_coverage_and_opaque_solids(self):
        self.assertEqual(set(self.parts),expected_paths('wildlife'))
        for path,parts in self.parts.items():
            for part in parts.values():
                self.assertTrue(part.voxels.cells,path)
                self.assertTrue(part.shadow,path)

    def test_deer_solids_and_knee_join(self):
        # The Hearthblock deer (doc 256) replaced the 2026-10-09 deer pilot with the
        # owner's approval; production must equal its authored cells.
        for name in ('body','head','neck','ears','antlers','leg'):
            actual={p:c for part in self.parts['assets/models/animals/deer/'+name+'.glb'].values() for p,c in part.voxels.cells.items()}
            self.assertEqual(actual,hearthblock.model('deer/'+name).cells,name)
        for species in ('deer','wolf'):
            knee=round(read_json(f'data/animals/{species}.json')['visual_pose']['knee_y']*16)
            parts=self.parts['assets/models/animals/'+species+'/leg.glb']
            upper=parts['Upper'].voxels.cells; lower=parts['Lower'].voxels.cells
            self.assertFalse(set(upper)&set(lower))
            self.assertTrue(any((x,knee-1,z) in lower for x,y,z in upper if y==knee))

    def test_sex_variants_and_ground_contact(self):
        for name in ('body','head','wing','wing_folded'):
            male=self.parts['assets/models/animals/duck/male_'+name+'.glb']['main'].voxels.cells
            female=self.parts['assets/models/animals/duck/female_'+name+'.glb']['main'].voxels.cells
            self.assertEqual(set(male),set(female))
            self.assertNotEqual(male,female)
        for name in ('rabbit/body','duck/foot'):
            cells=self.parts['assets/models/animals/'+name+'.glb']['main'].voxels.cells
            self.assertEqual(min(p[1] for p in cells),0)
        self.assertEqual(read_json('data/animals/wolf.json')['visual_scale'],[1,1,1])

    def test_cat_looks(self):
        # The colony's cat (doc 321): each look in cat.json is three parts of its own. The paws stand on the
        # ground; body and head keep the one-block footprint the cat walks by, and only the tail hangs past
        # the back, half a block at most; each joint sits where its part meets the body.
        looks=read_json('data/animals/cat.json')['looks']
        self.assertEqual(set(looks),{'tabby','ginger','black'})
        shapes=set()
        for look,entry in looks.items():
            cells={}
            for part in ('body','head','tail'):
                path=entry['model_parts'][part].removeprefix('res://')
                self.assertEqual(path,f'assets/models/animals/cat/{look}_{part}.glb')
                cells[part]=self.parts[path]['main'].voxels.cells
            core=set(cells['body'])|set(cells['head'])
            self.assertEqual(min(p[1] for p in cells['body']),0,look)
            self.assertTrue(all(-8<=x<8 and -8<=z<8 for x,_,z in core),look)
            self.assertTrue(all(-8<=x<8 and -8<=z<16 for x,_,z in cells['tail']),look)
            self.assertLess(max(p[1] for p in core|set(cells['tail'])),20,look)   # no taller than a block and a quarter
            for joint in ('head','tail'):
                _,y,z=[round(v*16) for v in entry['visual_pose'][joint]]
                box=cells[joint]
                self.assertTrue(min(p[1] for p in box)<=y<=max(p[1] for p in box),(look,joint))
                self.assertTrue(min(p[2] for p in box)-1<=z<=max(p[2] for p in box)+1,(look,joint))
            shapes.add(frozenset(core))
        self.assertEqual(len(shapes),3)   # three shapes, not one shape in three coats


if __name__=='__main__': unittest.main()
