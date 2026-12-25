import sqlite3, tempfile, unittest
from pathlib import Path
from unittest.mock import patch
from Sources import bridge


class RouteTests(unittest.TestCase):
    def test_direct_lookup_ignores_menu_limit_but_respects_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp).resolve()
            root = home / 'work'
            root.mkdir()
            (home / '.codex').mkdir()
            with sqlite3.connect(home / '.codex/state_5.sqlite') as db:
                db.execute('create table threads(id,name,title,cwd,archived,updated_at)')
                db.executemany('insert into threads values(?,null,"demo",?,0,?)',
                               [(str(i),str(root),i) for i in range(302)])
                db.execute('insert into threads values("outside",null,"other",?,0,1)', (str(home),))
                db.execute('insert into threads values("archived",null,"old",?,1,1)', (str(root),))
            with patch.object(bridge,'HOME',home), patch.object(bridge,'ROOT',root):
                self.assertEqual(len(bridge.dbrows()),300)
                self.assertEqual([r['id'] for r in bridge.dbrows('0')],['0'])
                for key in ('outside','archived','unknown'):
                    self.assertEqual(bridge.dbrows(key),[])
