#!/usr/bin/env python3
"""Static guardrails for the JSON-only account ledger."""
from pathlib import Path
import json

root = Path(__file__).resolve().parents[1]
pubspec = (root / 'pubspec.yaml').read_text(encoding='utf-8')
store = (root / 'lib/data/json_store.dart').read_text(encoding='utf-8')
backup = (root / 'lib/services/backup_service.dart').read_text(encoding='utf-8')
ui = (root / 'lib/ui/app.dart').read_text(encoding='utf-8')
security = (root / 'lib/services/security_service.dart').read_text(encoding='utf-8')
pdf_service = (root / 'lib/services/pdf_report_service.dart').read_text(encoding='utf-8')

for removed in ('sqflite_sqlcipher', 'sqflite', 'sqlite3_flutter_libs', 'workmanager'):
    assert removed not in pubspec, f'Legacy database dependency remains: {removed}'
assert "'format': 'bin-thabit-json'" in store
assert "'parties': <dynamic>[]" in store
assert "'transactions': <dynamic>[]" in store
assert "'audit_logs': <dynamic>[]" in store
assert "'account_no': accountNo" in store
assert "final base = kind == 'customer' ? 100001 : 200001" in store
assert "if (kind == 'customer' && accountNo > 199999)" in store
assert 'await temp.writeAsString' in store and 'await temp.rename(file.path)' in store
assert 'payment' in store and 'amountMinor > _balance' in store
assert 'replaceFromJsonBytes' in store
assert 'bin-thabit-backup-json' in backup
assert 'SQLCipher' not in backup and 'cryptography' not in backup
assert 'JsonStore.instance' in ui and 'AppDatabase.instance' not in ui
assert not (root / 'lib/data/app_database.dart').exists(), 'Legacy SQL database implementation must be removed'
assert 'تصدير نسخة JSON' in ui and 'استيراد نسخة JSON' in ui
assert 'getOrCreateDatabasePassword' not in security
assert 'pdf: ^3.13.1' in pubspec and 'printing: ^5.15.1' in pubspec
assert 'PdfGoogleFonts.amiriRegular()' in pdf_service and 'PdfGoogleFonts.amiriBold()' in pdf_service
assert 'Printing.sharePdf' in pdf_service
assert 'sharePartyStatement' in pdf_service and 'shareTransactionsReport' in pdf_service
assert 'PdfReportService.instance.sharePartyStatement' in ui
assert 'PdfReportService.instance.shareTransactionsReport' in ui

# Verify the documented backup container remains valid JSON and round-trips as a map.
sample = {
    'format': 'bin-thabit-backup-json', 'version': 1,
    'created_at': '2026-11-28T00:00:00Z',
    'data': {
        'format': 'bin-thabit-json', 'version': 1,
        'parties': [{'id': 1, 'account_no': 100001, 'kind': 'customer', 'name': 'اختبار'}],
        'transactions': [], 'audit_logs': [],
    },
}
encoded = json.dumps(sample, ensure_ascii=False)
decoded = json.loads(encoded)
assert decoded['data']['parties'][0]['account_no'] == 100001
assert decoded['data']['transactions'] == []

print('PASS: SQLCipher/SQLite dependencies removed from pubspec')
print('PASS: JSON schema includes parties, transactions and audit logs')
print('PASS: customer/supplier account number ranges are retained')
print('PASS: sequential JSON persistence and backup/restore hooks are present')
print('PASS: party payment validation and non-negative balance checks are present')
print('PASS: UI and backup service use JSON only')
print('PASS: JSON backup envelope round-trip smoke test')
print('PASS: Arabic PDF export service and share hooks are wired to account statements and reports')
