#!/usr/bin/python3
"""在隔离的 Chrome 临时目录读取苏苏的荣耀助手公开分路表，整批成功后再更新。"""
import datetime
import json
from pathlib import Path
import re
import subprocess
import tempfile
import sys
import os
from bs4 import BeautifulSoup

home = Path(__file__).resolve().parent
page = home / 'index.html'
chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
lanes = dict(youzou='游走', duikang='对抗路', zhonglu='中路', fayu='发育路', daye='打野')
segments = {'quanfenduan':'全分段', '1350':'1350+'}
tag = '<script id="snapshot" type="application/json">'

def read_table(profile, lane, segment):
    url = f'https://m.91m.top/ranking/lane/{lane}/{segment}'
    args = [chrome, '--headless', '--window-size=1920,1080', '--no-first-run',
            '--disable-background-networking', '--disable-extensions', '--lang=zh-CN',
            f'--user-data-dir={profile}', '--virtual-time-budget=15000', '--dump-dom', url]
    raw = subprocess.check_output(args, timeout=42, stderr=subprocess.DEVNULL).decode()
    tree = BeautifulSoup(raw, 'html.parser')
    selected = [t.get_text(strip=True) for t in tree.select('label.ant-radio-button-wrapper-checked')]
    stamp = re.search(r'(\d{4}-\d{2}-\d{2})\s*已更新', tree.get_text())
    if selected != ['全部大区 (版本)', lanes[lane], segments[segment]] or not stamp:
        raise ValueError(f'未取得指定分路、分段或榜单日期 {selected} {stamp} {tree.get_text(strip=True)[125:225]}')
    th = tree.select_one('table.vxe-table--header')
    columns = [c.get_text(strip=True) for c in th.select('tr')[-1].select('th')]
    if columns[1]!='胜率' or not columns[2].startswith('禁用') or columns[3]!='出场' or not columns[4].startswith('BP'):
        raise ValueError('榜单列名发生变化' + str(columns[:6]))
    rows = {}
    for row in tree.select_one('table.vxe-table--body').select('tr[rowid]'):
        uid = row['rowid']
        numbers = [float(td.get_text(strip=True)) for td in row.select('td')[2:6]]
        win, ban, pick, bp = numbers
        if not all(0 <= n <= 100 for n in numbers) or abs(ban+pick-bp) > 0.1 or win==0:
            raise ValueError('指标缺失或列顺序发生变化')
        rows[uid] = [win,ban,pick]
    if len(rows)<15:
        raise ValueError('表格不完整')
    return stamp[1],rows

def roll_history(previous, stamp):
    # 保留最近八期。当天重复刷新时只替换当前榜单。
    history = dict(previous.get('history', {}))
    old_date = previous['date']
    if old_date < stamp:
        history[old_date] = {
            f'{i}-{uid}': [normal,peak]
            for i, lane in enumerate(previous['lanes'])
            for uid, _, normal, peak in lane
        }
    dates = sorted(d for d in history if d < stamp)
    return {d:history[d] for d in dates[-7:]}

def refresh():
    old = page.read_text()
    before, rest = old.split(tag)
    value, after = rest.split('</script>',1)
    previous = json.loads(value)
    names = {r[0]:r[1] for lane in previous['lanes'] for r in lane}
    try:
        raw = subprocess.check_output(['/usr/bin/curl','-fsSL','--max-time','10','https://pvp.qq.com/web201605/js/herolist.json'])
        for hero in json.loads(raw):
            if re.fullmatch(r'[\u4e00-\u9fff（）()·]+',hero['cname']):
                names[str(int(hero['ename']))] = hero['cname']
    except (OSError,ValueError,KeyError,subprocess.SubprocessError):
        pass
    dates, result = set(), []
    with tempfile.TemporaryDirectory(prefix='star-ranking-') as profile:
        for lane in lanes:
            merged = {}
            for j,segment in enumerate(segments):
                print(lanes[lane],segments[segment],flush=True)
                try:
                    stamp,rows = read_table(profile,lane,segment)
                except ValueError:
                    stamp,rows = read_table(profile,lane,segment)
                print(stamp, len(rows),'条',flush=True)
                dates.add(stamp)
                for uid, values in rows.items():
                    if uid not in names:
                        raise ValueError('尚未识别新英雄编号 '+uid)
                    merged.setdefault(uid,[uid,names[uid],None,None])[2+j] = values
            result.append(list(merged.values()))
    if len(dates)!=1 or stamp<previous['date'] or stamp>datetime.date.today().isoformat():
        raise ValueError('数据日期不一致、过早或超前')
    payload = json.dumps(dict(date=stamp,lanes=result,history=roll_history(previous,stamp)),ensure_ascii=False,separators=(',',':'))
    if page.read_text()!=old:
        raise ValueError('页面已发生变化，请重试')
    with tempfile.NamedTemporaryFile('w',dir=home,delete=False) as temp:
        temp.write(before+tag+payload+'</script>'+after)
    os.replace(temp.name,page)
    print('已保存 '+stamp+' 五路榜单。')
    if '--no-open' not in sys.argv:
        subprocess.run(['/usr/bin/open',str(page)])

if __name__=='__main__':
    try:
        refresh()
    except Exception as exc:
        print('未能更新，原榜单保留。', str(exc)[:220])
        sys.exit(1)
