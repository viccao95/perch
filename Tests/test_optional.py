"""A Mac without developer services can still use the local workspace."""
from contextlib import redirect_stdout
import io
import json
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

class OptionalServices(unittest.TestCase):
    def test_docker_not_installed(self):
        source = Path(__file__).resolve().parents[1]/'Sources/containers.py'
        for english, expected in [(True,'Docker CLI not found'),(False,'找不到 Docker CLI')]:
            with patch.dict(os.environ), patch('shutil.which',return_value=None), patch('subprocess.run') as run:
                out = io.StringIO()
                with redirect_stdout(out):
                    runpy.run_path(str(source),init_globals=dict(request={'op':'docker-list'},remoteMode=False,perchEnglish=english))
                self.assertIn(expected,json.loads(out.getvalue())['error'])
                run.assert_not_called()
