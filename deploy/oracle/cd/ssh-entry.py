#!/usr/bin/python3
import os,re,shlex

args=shlex.split(os.environ.get('SSH_ORIGINAL_COMMAND',''))
allowed=args in [['status'],['rollback']] or (len(args)==3 and args[0]=='deploy' and re.fullmatch('[0-9a-f]{40}',args[1]) and re.fullmatch('[0-9a-f]{64}',args[2]))
if not allowed:raise SystemExit('Comando no permitido')
os.execv('/usr/bin/sudo',['sudo','-n','/usr/local/sbin/hotel-api-cd',*args])
