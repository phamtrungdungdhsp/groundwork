# NestJS + TypeORM Reference

Part 1 of `SKILL.md` applies as written. This file maps it onto NestJS: where each layer's files go,
how Nest's dependency injection is wired without breaking the import rules, and boilerplate.

## Project Structure

```
src/
├── main.ts                          # bootstrap: configureHttpApp, start listening
├── app.module.ts                    # root wiring: ConfigModule, DatabaseModule, provider modules, domain modules
├── common/
│   ├── config/
│   │   ├── configuration.ts         # typed settings read from the environment (incl. <DEP>_PROVIDER)
│   │   └── env.validation.ts        # invalid environment fails at boot
│   ├── errors/
│   │   └── app.error.ts             # app-wide errors only (InternalError); no HTTP status here
│   ├── clock.ts                     # time source, swappable in tests
│   └── ports/
│       └── {dep}.port.ts            # interface + Symbol token for one external dependency
├── application/
│   └── {domain}/                    # one business domain, e.g. member, asset, policy, grant
│       ├── {domain}.module.ts       # Nest module: declares the controller and the use cases
│       ├── {domain}.controller.ts   # HTTP handlers: parse, call use case, map result/error
│       ├── {domain}.usecase.ts      # @Injectable() class + its own input/output/error types
│       ├── {subgroup}.usecase.ts    # optional, e.g. member/invitation.usecase.ts
│       └── dto/
│           └── {domain}.dto.ts      # request/response classes (class-validator) + mapping from use case types
├── shared/
│   └── {rule}.ts                    # business logic or view types several domains need
└── infrastructure/
    ├── http/                        # HTTP tools; the only part of infrastructure HTTP files may use
    │   ├── http-app.ts              # configureHttpApp: ValidationPipe + global filter (main.ts and tests)
    │   ├── guards/
    │   │   └── {auth}.guard.ts      # authentication, per-route caller allowlists
    │   └── middleware/
    │       └── all-exceptions.filter.ts # renders one { error: {...} } envelope for anything thrown
    ├── database/
    │   ├── database.module.ts       # @Global(): DataSource + every repository as a provider
    │   ├── data-source.ts           # DataSource options, also used by the TypeORM CLI
    │   ├── migrations/
    │   ├── entities/
    │   │   └── {table}.entity.ts    # TypeORM entities, all of them here
    │   └── repositories/
    │       └── {table}.repository.ts    # extends Repository<Entity>; queries only
    └── {dep}/                       # one folder per port, named like common/ports/{dep}.port.ts
        ├── {dep}-provider.module.ts # factory: binds the port token by <DEP>_PROVIDER, exports it
        ├── {vendor}.{dep}.ts        # real implementation, e.g. smtp.mail.ts, paypal.payment.ts
        └── mock.{dep}.ts            # stand-in implementing the same port, behaves like the real thing
```

### Why the controller lives in application/{domain}/

This is the NestJS layout of the general rules in Part 1 of `SKILL.md`. A Nest module must declare its
controller and its providers together, so `{domain}.module.ts`, `{domain}.controller.ts` and `dto/`
sit in `application/{domain}/` next to the use cases, and there is no `controllers/` folder. Here,
unlike the general rule, the HTTP code follows the business domain one to one.

The project's `.groundwork/layers` says `framework=nestjs`, and the layer check then treats
`*.controller.ts`, `*.module.ts` and `dto/` as the module's **HTTP files**:

- they may import the other files of their module (the controller calls the use case, the DTO maps
  the use case's types, the module lists both);
- from infrastructure they may import only `infrastructure/http/` (a guard for `@UseGuards`);
- use case files keep every application rule: they never import an HTTP file or another use case
  file of their module, and they may use any part of infrastructure.

```
application/member/member.module.ts
    controllers: [MemberController]                     ← ./member.controller.js
    providers:   [MemberUsecase, InvitationUsecase]     ← ./member.usecase.js, ./invitation.usecase.js
```

Repositories and port implementations come from `@Global()` modules in `infrastructure/`, imported
once in `app.module.ts`. No domain module imports `DatabaseModule` or a provider module, so the HTTP
files never import repositories.

### Imports and modules

NestJS 12 is ESM only: the project has `"type": "module"`, TypeScript uses `module: nodenext`, and a
relative import names the compiled file, ending in `.js` (`../../application/member/member.usecase.js`).
Use relative imports inside `src/`. The layer check also understands the `src/…` and `@/…` aliases,
but plain `tsc` doesn't rewrite them at runtime, so the scaffold doesn't use them; a different alias
is not checked at all.

### Tests

Tests use Node's own runner (`node:test` and `node:assert`): `{name}.test.ts` next to the code for
unit tests, `test/*.test.ts` for HTTP tests that start the app on a free port. `npm test` compiles
with `tsc` and runs every `*.test.js`. Ports are replaced by stand-ins that behave like the real thing.

---

## Naming Conventions

| What | Pattern | Example |
|---|---|---|
| Application module | business domain noun | `member/`, `grant/` (never `revoke/`, `lease/`) |
| Use case file / class | `{domain}.usecase.ts` / `{Domain}Usecase` | `member.usecase.ts` / `MemberUsecase` |
| Use case error | `{Domain}Error` with a `kind`, in the use case file | `MemberError('last_owner')` |
| Controller | `{domain}.controller.ts` / `{Domain}Controller` | `member.controller.ts` |
| Domain module | `{domain}.module.ts` / `{Domain}Module`, in `application/{domain}/` | `MemberModule` |
| DTO file / classes | `{domain}.dto.ts` / `{Action}{Resource}Request`, `...Response` | `InviteMemberRequest` |
| Entity | `{table}.entity.ts` / `{Resource}Entity` | `member.entity.ts` / `MemberEntity` |
| Repository | `{table}.repository.ts` / `{Resource}Repository` | `MemberRepository` |
| Port | `common/ports/{dep}.port.ts` / interface + `{DEP}` Symbol token | `MailService` + `MAIL` |
| Provider setting | `<DEP>_PROVIDER` | `MAIL_PROVIDER=smtp\|log` |

---

## Boilerplate Templates

### Port (`common/ports/mail.port.ts`)

```typescript
export const MAIL = Symbol('MAIL');

/** What the application needs, named by what it does, never by the vendor. */
export interface MailService {
  send(to: string, subject: string, body: string): Promise<void>;
}
```

### Provider module (`infrastructure/mail/mail-provider.module.ts`)

Both implementations (`SmtpMail`, `LogMail`) implement `MailService`. Only this module and the Nest
modules that import it (the wiring) name them; use cases inject `MAIL`.

```typescript
import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { MAIL } from '../../common/ports/mail.port.js';
import { LogMail } from './log.mail.js';
import { SmtpMail } from './smtp.mail.js';

@Module({
  providers: [
    {
      provide: MAIL,
      inject: [ConfigService],
      // MAIL_PROVIDER picks the implementation; an unknown value fails at boot.
      useFactory: (config: ConfigService) => {
        switch (config.getOrThrow<string>('MAIL_PROVIDER')) {
          case 'smtp': return new SmtpMail(config.getOrThrow('SMTP_URL'));
          case 'log': return new LogMail();
          default: throw new Error('MAIL_PROVIDER must be smtp or log');
        }
      },
    },
  ],
  exports: [MAIL],
})
export class MailProviderModule {}
```

Not `@Global()`: each domain module that needs the port imports the provider module (see "Domain
module" below), so the module says what it depends on. `app.module.ts` may import it too.

### Entity (`infrastructure/database/entities/member.entity.ts`)

```typescript
import { Column, CreateDateColumn, Entity, PrimaryGeneratedColumn } from 'typeorm';

@Entity('members')
export class MemberEntity {
  @PrimaryGeneratedColumn('uuid') id!: string;
  @Column({ name: 'organization_id', type: 'uuid' }) organizationId!: string;
  @Column({ type: 'varchar' }) email!: string;
  @Column({ type: 'varchar' }) status!: string;
  @CreateDateColumn({ name: 'created_at', type: 'timestamptz' }) createdAt!: Date;
}
```

### Repository (`infrastructure/database/repositories/member.repository.ts`)

```typescript
import { Injectable } from '@nestjs/common';
import { DataSource, Repository } from 'typeorm';
import { MemberEntity } from '../entities/member.entity.js';

// Extends Repository<T>: create/save/findOne/update come for free, and use cases call them directly.
// Add a method only for a query the base class can't express clearly. Queries only: no business rules.
@Injectable()
export class MemberRepository extends Repository<MemberEntity> {
  constructor(dataSource: DataSource) {
    super(MemberEntity, dataSource.manager);
  }

  findInOrganization(organizationId: string, id: string) {
    return this.findOneBy({ organizationId, id });
  }
}
```

### Use case (`application/member/member.usecase.ts`)

```typescript
import { Inject, Injectable } from '@nestjs/common';
import { MAIL, MailService } from '../../common/ports/mail.port.js';
import { MemberRepository } from '../../infrastructure/database/repositories/member.repository.js';

/** The use case's own input and output types: never DTOs or entities. */
export interface SuspendMember { organizationId: string; memberId: string; actor: string }
export interface MemberView { id: string; email: string; status: string }

/** Why it failed, in business terms. Lives here, not in common/errors. */
export class MemberError extends Error {
  constructor(readonly kind: 'not_found' | 'not_allowed' | 'last_owner') { super(kind); }
}

@Injectable()
export class MemberUsecase {
  constructor(
    private readonly members: MemberRepository,     // repositories: concrete, from DatabaseModule
    @Inject(MAIL) private readonly mail: MailService, // everything else: a port token
  ) {}

  async suspend(input: SuspendMember): Promise<MemberView> {
    // 1. Business rules (rights, invariants)
    const member = await this.members.findInOrganization(input.organizationId, input.memberId);
    if (!member) throw new MemberError('not_found');
    // ... rules ...
    await this.mail.send(member.email, 'Suspended', '...');
    // 2. Convert the entity into the use case's own type
    return { id: member.id, email: member.email, status: 'suspended' };
  }
}
```

### DTO (`application/member/dto/member.dto.ts`)

```typescript
import { IsUUID } from 'class-validator';
import { MemberView } from '../member.usecase.js';

export class SuspendMemberParams {
  @IsUUID() organizationId!: string;
  @IsUUID() memberId!: string;
}

export class MemberResponse {
  id!: string;
  email!: string;
  status!: string;

  static from(view: MemberView): MemberResponse {
    return Object.assign(new MemberResponse(), view);
  }
}
```

### Controller (`application/member/member.controller.ts`)

```typescript
import { ConflictException, Controller, ForbiddenException, NotFoundException, Param, Post, UseGuards } from '@nestjs/common';
import { UserGuard } from '../../infrastructure/http/guards/user.guard.js'; // infrastructure/http: allowed
import { MemberResponse, SuspendMemberParams } from './dto/member.dto.js';
import { MemberError, MemberUsecase } from './member.usecase.js';

@Controller('organizations/:organizationId/members')
@UseGuards(UserGuard)
export class MemberController {
  constructor(private readonly members: MemberUsecase) {}

  @Post(':memberId/suspend')
  async suspend(@Param() params: SuspendMemberParams): Promise<MemberResponse> {
    try {
      const view = await this.members.suspend({ ...params, actor: 'from-guard' });
      return MemberResponse.from(view);
    } catch (error) {
      // Map business errors to HTTP here; anything else reaches the global filter as a 500.
      if (error instanceof MemberError) {
        if (error.kind === 'not_found') throw new NotFoundException('not_found');
        if (error.kind === 'not_allowed') throw new ForbiddenException('forbidden');
        if (error.kind === 'last_owner') throw new ConflictException('last_owner');
      }
      throw error;
    }
  }
}
```

### Domain module (`application/member/member.module.ts`)

```typescript
import { Module } from '@nestjs/common';
import { MailProviderModule } from '../../infrastructure/mail/mail-provider.module.js';
import { MemberController } from './member.controller.js';
import { MemberUsecase } from './member.usecase.js';

@Module({
  imports: [MailProviderModule],   // wiring: binds MAIL for MemberUsecase
  controllers: [MemberController],
  providers: [MemberUsecase],
})
export class MemberModule {}
```

Register `MemberModule` in `app.module.ts`. The domain module is wiring: it is the only file of
`application/{domain}/` that may import a provider module from `infrastructure/{dep}/`.

In a test, pick the stand-in the same way: set `<DEP>_PROVIDER=log`/`mock`, or
`Test.createTestingModule(...).overrideProvider(MAIL).useValue(new LogMail())`. A test file may import
the stand-in directly.

---

## Adding a New Domain — Checklist

1. Entity + repository under `infrastructure/database/` (skip if they exist), and a migration.
2. A port in `common/ports/{dep}.port.ts` and its implementations (real and mock, both implementing
   the port) + provider module in `infrastructure/{dep}/` for any new external dependency; import the
   provider module in the domain modules that need it.
3. `application/{domain}/{domain}.usecase.ts`: own input/output/error types, business rules,
   repositories and port tokens injected.
4. `application/{domain}/dto/{domain}.dto.ts`, `{domain}.controller.ts` and `{domain}.module.ts` in
   the same folder; register the module in `app.module.ts`.
5. `{domain}.usecase.test.ts` next to the use case (ports replaced by stand-ins that behave like the
   real thing) and an HTTP test under `test/`.
6. Run `scripts/check-layers.sh`.

---

## Common Violations to Flag

| Violation | Fix |
|---|---|
| `DataSource`, query builder or raw SQL in a `*.usecase.ts` | Move it into a repository under `infrastructure/database/repositories/` |
| Business `if/else` in a controller | Move it to the use case |
| A controller, DTO or domain module importing from `infrastructure/` outside `infrastructure/http/` | Inject the use case; repositories reach use cases through the global `DatabaseModule` |
| A use case importing its controller, DTO or module | The arrow goes the other way: HTTP files use the use case |
| A use case importing another domain's use case, or another use case file of its own domain | Move the shared part to `shared/` (rule) or `infrastructure/` (query, client), or duplicate it |
| A guard, middleware or filter outside `infrastructure/http/` | Move it to `infrastructure/http/guards/` or `infrastructure/http/middleware/` |
| A use case wrapping `findOne`/`update` in a repository method only to give it a business name | Call the repository's `findOne`/`update` from the use case |
| `setTimeout`/`sleep` or `new Date()` in a test | Inject the `Clock` from `common/clock.ts`; await the completion signal |
| A use case returning an entity or a DTO | Return the use case's own type; the controller maps it to a DTO |
| A vendor SDK (AWS, Stripe, Keycloak…) imported outside `infrastructure/` | Put it behind a port in `common/ports/` with an implementation in `infrastructure/{dep}/` |
| A use case injecting a concrete provider class instead of the port token | Inject the token with `@Inject(TOKEN)` |
| A use case, controller or DTO importing anything from `infrastructure/{dep}/` of a port (`new PaypalPayment()`, `MockPayment`) | Inject the port token; only `app.module.ts` or a domain's `*.module.ts` imports the provider module |
| A mock that is not an implementation of the port, or `if (provider === 'mock')` in a use case | The mock implements the port; the provider module picks it by `<DEP>_PROVIDER` |
| An HTTP status or Nest HTTP exception thrown from `application/` | Throw `{Domain}Error`; the controller maps it |
