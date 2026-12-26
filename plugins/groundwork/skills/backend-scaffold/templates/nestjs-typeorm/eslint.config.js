import { defineConfig } from 'eslint/config';
import tseslint from 'typescript-eslint';

export default defineConfig(
  { ignores: ['dist/', '.test-dist/', 'node_modules/'] },
  tseslint.configs.recommended,
  {
    rules: {
      // Only Nest's Logger, so nothing (secrets included) is printed by accident.
      'no-console': 'error',
      '@typescript-eslint/no-explicit-any': 'error',
      '@typescript-eslint/no-unused-vars': ['error', { argsIgnorePattern: '^_' }],
    },
  },
);
