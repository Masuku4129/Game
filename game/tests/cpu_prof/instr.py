import re,sys,os
src,dst=sys.argv[1],sys.argv[2]
extra=set(sys.argv[3:])  # file:func
for f in os.listdir(src+'/scripts'):
    if not f.endswith('.gd'): continue
    t=open(f'{src}/scripts/{f}').read().split('\n')
    out=[];changed=False
    for ln in t:
        m=re.match(r'^func (\w+)\((.*?)\)\s*(->\s*([\w\[\]\.]+))?\s*:\s*$',ln)
        if m and (m.group(1) in('_process','_physics_process') or f'{f}:{m.group(1)}' in extra) and f not in('perf.gd',):
            name,args,_,rt=m.groups()
            argn=[a.split(':')[0].split('=')[0].strip() for a in args.split(',') if a.strip()]
            call=f'{name}__impl({", ".join(argn)})'
            key=f'{f}:{name}'
            out.append(f'func {name}({args}){(" -> "+rt) if rt else ""}:')
            out.append(f'\tvar __t := Time.get_ticks_usec()')
            if rt and rt!='void':
                out.append(f'\tvar __r = {call}')
                out.append(f'\t__PROF("{key}", Time.get_ticks_usec() - __t)')
                out.append(f'\treturn __r')
            else:
                out.append(f'\t{call}')
                out.append(f'\t__PROF("{key}", Time.get_ticks_usec() - __t)')
            out.append(ln.replace(f'func {name}(',f'func {name}__impl(',1))
            changed=True
        else: out.append(ln)
    if changed:
        out.append('\nstatic func __PROF(k: String, us: int) -> void:\n\tvar d: Dictionary = Engine.get_meta("PROF")\n\tvar e: Array = d.get(k, [])\n\tif e.is_empty():\n\t\te = [0, 0, 0, 0]\n\t\td[k] = e\n\te[0] += us\n\te[1] += 1\n\tif us > 8000:\n\t\te[3] += 1\n\tif us > e[2]:\n\t\te[2] = us\n')
    open(f'{dst}/scripts/{f}','w').write('\n'.join(out))
