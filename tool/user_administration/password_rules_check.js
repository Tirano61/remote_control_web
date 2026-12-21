'use strict';

// Gives the passwords of test/features/user_administration/domain/password_change_test.dart
// to the ChangeUserPasswordDto of the backend (WEB Prompt 43), and says whether it
// answers as the console's PasswordRules.administrativeChange does.
//
//   node tool/user_administration/password_rules_check.js --backend <compiled backend dir>
//
// <compiled backend dir> is a checkout of remote_control_backend after `nest build`,
// with its node_modules: `dist/auth/users/dto/change-user-password.dto.js` is
// loaded from it. Nothing is sent anywhere.

const path = require('node:path');

const at = process.argv.indexOf('--backend');
if (at < 0) {
  console.error('usage: --backend <compiled backend dir>');
  process.exit(2);
}
const backend = path.resolve(process.argv[at + 1]);
const load = (name) => require(require.resolve(name, { paths: [backend] }));
require(require.resolve('reflect-metadata', { paths: [backend] }));
const { validateSync } = load('class-validator');
const { plainToInstance } = load('class-transformer');
const { ChangeUserPasswordDto } = require(path.join(backend, 'dist/auth/users/dto/change-user-password.dto.js'));

// Exactly what the Dart test says of each one.
const accepted = [
  'Abcdefgh12', 'Abcdefghi!', 'Abc defghi', 'Abcdefghñi', ' Abc12345 ', '.Abcd12345',
  `Aa1${'x'.repeat(47)}`, 'NuevaClave2026',
];
const refused = [
  '', 'Abcdef123', 'Abc12', `Aa1${'x'.repeat(48)}`, 'abcdefgh12', 'ABCDEFGH12',
  'Abcdefghij', 'Abcdefgh_ij',
];

const takes = (newPassword) => validateSync(plainToInstance(ChangeUserPasswordDto, { newPassword })).length === 0;
let differences = 0;
for (const [values, expected] of [[accepted, true], [refused, false]]) {
  for (const value of values) {
    if (takes(value) !== expected) {
      differences++;
      console.log(`DIFFERENT: ${JSON.stringify(value)} — the backend ${expected ? 'refuses' : 'accepts'} it`);
    }
  }
}
console.log(`${accepted.length + refused.length} passwords, ${differences} differences`);
process.exit(differences === 0 ? 0 : 1);
