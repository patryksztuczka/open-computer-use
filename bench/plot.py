import json
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

root=Path(__file__).resolve().parent.parent
data=json.loads((root/'evidence/benchmark-summary.json').read_text())
native,opened=data['implementations']
labels=[('Plain-text paste' if t['task']=='clipboard paste' else t['task'].capitalize()) for t in native['tasks']]
y=np.arange(len(labels))
plt.rcParams.update({'font.size':11,'svg.fonttype':'none','text.color':'#222222','axes.labelcolor':'#222222','xtick.color':'#222222','ytick.color':'#222222'})
fig,ax=plt.subplots(figsize=(9,5.2),layout='constrained')
for arm,offset,color,label in [(native,-.18,'#4466cc','Codex native'),(opened,.18,'#dd8844','Open MCP')]:
 vals=np.array([t['medianMs'] for t in arm['tasks']])
 lows=np.array([t['minMs'] for t in arm['tasks']]); highs=np.array([t['maxMs'] for t in arm['tasks']])
 bars=ax.barh(y+offset,vals,height=.31,label=label,color=color,xerr=np.stack([vals-lows,highs-vals]),error_kw={'ecolor':'#222222','elinewidth':1,'capsize':2})
 ax.bar_label(bars,labels=[str(int(x)) for x in vals],padding=7,fontsize=10.5)
ax.set_yticks(y,labels);ax.invert_yaxis();ax.set_xlabel('Action + fresh screenshot observation, milliseconds')
ax.set_title('Local AppKit fixture · 3 runs per implementation · 24/24 checks each',loc='left',fontsize=11,pad=17)
ax.set_xlim(0,1100);ax.xaxis.grid(True,color='#dddddd',linewidth=.6);ax.set_axisbelow(True)
for spine in ax.spines.values():spine.set_visible(False)
ax.tick_params(axis='both',length=0);ax.legend(loc='lower right',frameon=False)
fig.savefig(root/'evidence/tool-latency.png',dpi=180)
fig.savefig(root/'evidence/tool-latency.svg')
svg=(root/'evidence/tool-latency.svg').read_text();svg=svg[svg.index('<svg'):]
svg=svg.replace('width="648pt" height="374.4pt"','width="100%"')
for old,new in [('#ffffff','none'),('#222222','var(--foreground)'),('#dddddd','var(--border)'),('#4466cc','var(--chart-1)'),('#dd8844','var(--chart-2)')]:svg=svg.replace(old,new)
(root/'evidence/benchmark-chart.html').write_text('<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;background:transparent}.plot-scroll{overflow-x:auto}figure{margin:0;min-width:700px}figure svg{width:100%;height:auto;display:block}</style></head><body><div class="plot-scroll"><figure aria-label="Median task latencies in milliseconds. Error bars show minimum and maximum across three runs.">'+svg+'</figure></div></body></html>')
