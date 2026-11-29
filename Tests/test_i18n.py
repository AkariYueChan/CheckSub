'''Switching the interface language inside one process: calendar, validation, sample data, rates and the bridge.'''
import json
import re
import sys
import tempfile
import threading
import types
import unittest
from datetime import date
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'App'))
sys.modules.setdefault('checksub_network', types.SimpleNamespace(get_quote=lambda _: None))
import i18n
import ios_backend
import ledger


class LanguageSwitchTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / 'ledger.sqlite3'
        i18n.set_language('en')
        self.addCleanup(i18n.set_language, 'en')
        ledger.initialize(self.path)

    def subscribe(self, name, **changes):
        body = dict(name=name, amount='22', currency='TWD', cycle='monthly', renewal_date='2028-01-31')
        with ledger.database(self.path) as db:
            return ledger.save_subscription(db, body | changes)

    def events(self, month='2028-02'):
        with ledger.database(self.path) as db:
            return ledger.calendar_events(db, date.fromisoformat(month + '-01'))

    def set_display(self, code):
        with ledger.database(self.path) as db:
            db.execute('UPDATE preferences SET display_currency=? WHERE singleton=1', (code,))

    def dashboard(self, demo=False):
        with ledger.database(self.path) as db:
            return ledger.dashboard(db, date(2028, 2, 1), demo=demo, today=date(2028, 2, 10))

    def problem(self, **changes):
        body = dict(name='X', amount='1', currency='TWD', cycle='monthly', renewal_date='2028-01-31') | changes
        with ledger.database(self.path) as db:
            with self.assertRaises(ledger.Problem) as caught:
                ledger.save_subscription(db, body)
        return str(caught.exception), caught.exception.status

    def test_calendar_labels_switch_but_names_and_uids_stay(self):
        self.subscribe('季付 Plan', end_date='2028-02-29', reminder_dates=['2028-02-29'], notes='Music')
        en = self.events()
        i18n.set_language('zh-Hans')
        zh = self.events()
        self.assertEqual([e['title'] for e in en], ['季付 Plan · Charge, Expiration, Reminder'])
        self.assertEqual([e['title'] for e in zh], ['季付 Plan · 扣款、到期、提醒'])
        self.assertEqual([(e['uid'], e['day']) for e in en], [(e['uid'], e['day']) for e in zh])
        self.assertEqual(self.events('2028-03'), [])

    def test_prepaid_and_expiration_labels(self):
        self.subscribe('付清', prepaid=True, include_in_bill=True, renewal_date='2028-02-02', end_date='2028-02-19')
        self.assertEqual([e['title'] for e in self.events()], ['付清 · Prepaid', '付清 · Expiration'])
        i18n.set_language('zh-Hans')
        self.assertEqual([e['title'] for e in self.events()], ['付清 · 已付清', '付清 · 到期'])

    def test_validation_messages_switch_and_keep_status_and_codes(self):
        en_date = self.problem(renewal_date='bad')
        en_yen = self.problem(currency='JPY', amount='1.5')
        en_name = self.problem(name='')
        i18n.set_language('zh-Hans')
        self.assertEqual(en_date, ('Enter a valid first charge date.', 400))
        self.assertEqual(self.problem(renewal_date='bad'), ('请填写有效的起算续费日。', 400))
        self.assertEqual(en_yen, ('Enter a whole amount for JPY.', 400))
        self.assertEqual(self.problem(currency='JPY', amount='1.5'), ('JPY 金额仅支持整数。', 400))
        self.assertEqual(en_name, ('Enter the subscription name.', 400))
        self.assertEqual(self.problem(name=''), ('请填写订阅名称。', 400))
        self.assertEqual(self.problem(end_date='2020-01-01'), ('到期日须晚于或等于起算续费日。', 400))
        i18n.set_language('en')
        self.assertEqual(self.problem(end_date='2020-01-01'), ('The end date must be on or after the first charge date.', 400))

    def test_sample_ledger_presentation_values_switch(self):
        en = self.dashboard(demo=True)
        i18n.set_language('zh-Hans')
        zh = self.dashboard(demo=True)
        self.assertEqual(set(en['categories']), {'Music', 'Cloud storage', 'Design', 'Productivity', 'Entertainment', 'Lifestyle'})
        self.assertEqual(set(zh['categories']), {'音乐', '云存储', '设计', '效率', '影音', '生活'})
        names = lambda d: {s['id']: s['name'] for s in d['subscriptions']}
        self.assertEqual(names(en)[6], 'Coffee bean delivery')
        self.assertEqual(names(zh)[6], '咖啡豆配送')
        self.assertEqual(names(en)[1], names(zh)[1])
        self.assertEqual({m['label'] for m in zh['payment_methods']} >= {'日常消费卡', '支付宝', '微信支付', 'PayPal'}, True)
        self.assertIn('Everyday Visa', {m['label'] for m in en['payment_methods']})
        ident = lambda d: [(m['id'], m['kind'], m['network'], m['last4']) for m in d['payment_methods']]
        self.assertEqual(ident(en), ident(zh))
        self.assertEqual({m['id']: m['network'] for m in zh['payment_methods']}[2], 'UnionPay')  # stored identifier, not presentation text
        self.assertEqual([(s['id'], s['amount'], s['currency']) for s in en['subscriptions']],
                         [(s['id'], s['amount'], s['currency']) for s in zh['subscriptions']])

    def test_currency_names_and_mop_rate_source(self):
        en = self.dashboard()
        i18n.set_language('zh-Hans')
        zh = self.dashboard()
        names = lambda d: {c['code']: c['name'] for c in d['currencies']}
        self.assertEqual((names(en)['USD'], names(en)['MOP']), ('US dollar', 'Macanese pataca'))
        self.assertEqual((names(zh)['USD'], names(zh)['MOP']), ('美元', '澳门币'))
        self.assertEqual(set(names(en)), set(names(zh)))
        self.set_display('MOP')
        zh = self.dashboard()
        i18n.set_language('en')
        en = self.dashboard()
        self.assertEqual((en['display_currency'], zh['display_currency']), ('MOP', 'MOP'))
        self.assertTrue(en['fx']['source'].endswith(' · 1 HKD = 1.03 MOP'), en['fx']['source'])
        self.assertTrue(zh['fx']['source'].endswith('澳门币按 1 港元兑 1.03 澳门币折算'), zh['fx']['source'])
        self.assertTrue(en['fx']['source'].startswith('Frankfurter · ECB'))
        self.assertTrue(zh['fx']['source'].startswith('Frankfurter · 欧洲央行'))

    def test_user_records_are_never_translated(self):
        self.set_display('CNY')
        self.subscribe('Music', currency='CNY', category='Music', notes='Uncategorized')
        self.subscribe('无类别', currency='CNY')
        en = self.dashboard()
        i18n.set_language('zh-Hans')
        zh = self.dashboard()
        rows = {s['name']: s for s in zh['subscriptions']}
        self.assertEqual((rows['Music']['category'], rows['Music']['notes']), ('Music', 'Uncategorized'))
        self.assertEqual(rows['无类别']['category'], '')
        self.assertIn('Music', json.dumps(zh['category_breakdown'], ensure_ascii=False))
        self.assertIn('未分类', json.dumps(zh['category_breakdown'], ensure_ascii=False))
        self.assertIn('Uncategorized', json.dumps(en['category_breakdown']))
        self.assertNotIn('未分类', json.dumps(en['category_breakdown'], ensure_ascii=False))

    def test_rate_refresh_failure_message(self):
        with mock.patch.object(ledger, 'get_quote', side_effect=OSError):
            for language, expected in (('en', 'ECB, New Taiwan dollar rates could not be refreshed. Cached rates are still in use.'),
                                       ('zh-Hans', '欧洲央行、新台币报价未更新，已保留本地缓存。')):
                i18n.set_language(language)
                with self.assertRaises(ledger.Problem) as caught:
                    ledger.refresh_rates(self.path)
                self.assertEqual((str(caught.exception), caught.exception.status), (expected, 503))

    def test_bridge_operations_share_one_process(self):
        reply = json.loads(ios_backend.set_ui_language('zh-Hans'))
        self.assertEqual(reply, {'status': 200, 'payload': {'language': 'zh-Hans'}})
        ios_backend.start(str(self.root / 'bridge'))
        error = lambda method, target: json.loads(ios_backend.api(method, target, '{}'))
        self.assertEqual(error('POST', '/api/subscriptions?demo=1')['payload']['error'], '示例账本只读。')
        self.assertEqual(error('GET', '/api/calendar?month=2028-13')['payload']['error'], '请填写有效的月份。')
        self.assertEqual(error('GET', '/api/nothing')['payload']['error'], '接口不存在。')
        self.assertEqual(json.loads(ios_backend.set_ui_language('en'))['payload'], {'language': 'en'})
        self.assertEqual(error('POST', '/api/subscriptions?demo=1')['payload']['error'], 'The sample ledger is read-only.')
        self.assertEqual(error('GET', '/api/calendar?month=2028-13')['payload']['error'], 'Enter a valid month.')
        self.assertEqual(error('GET', '/api/calendar?month=2028-02&demo=1')['status'], 403)
        bad = json.loads(ios_backend.set_ui_language('fr'))
        self.assertEqual((bad['status'], bad['payload']['error']), (400, 'Unsupported interface language.'))
        self.assertEqual(json.loads(ios_backend.set_ui_language('zh_CN'))['payload']['language'], 'zh-Hans')
        self.assertEqual(json.loads(ios_backend.set_ui_language('fr'))['payload']['error'], '不支持的界面语言。')

    def test_call_pins_language_and_threads_take_explicit_language(self):
        i18n.set_language('zh-Hans')

        @i18n.pinned
        def call():
            i18n.set_language('en')  # the selection changes while the call is running
            return i18n.T('Charge')

        self.assertEqual(call(), '扣款')
        self.assertEqual(i18n.T('Charge'), 'Charge')
        seen = []

        def worker(language):
            with i18n.using(language):
                seen.append(i18n.T('Charge'))

        thread = threading.Thread(target=worker, args=('zh-Hans',))
        thread.start()
        thread.join()
        self.assertEqual(seen, ['扣款'])

    def test_background_rate_refresh_receives_the_captured_language(self):
        updater = ios_backend.RateUpdater(self.path)
        updater.retry_after = 0
        seen, done = [], threading.Event()

        def fake_refresh(path):
            seen.append(i18n.current())
            done.set()

        with mock.patch.object(ios_backend, 'refresh_rates', fake_refresh):
            i18n.set_language('zh-Hans')
            updater.automatic()
            i18n.set_language('en')
            self.assertTrue(done.wait(5))
        self.assertEqual(seen, ['zh-Hans'])

    def test_catalog_placeholders_match(self):
        for en, zh in i18n.catalog().items():
            self.assertEqual(set(re.findall(r'{(\w+)}', en)), set(re.findall(r'{(\w+)}', zh)), en)


if __name__ == '__main__':
    unittest.main()
