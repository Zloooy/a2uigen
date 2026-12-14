/// Compatibility shim: SchemaEmitter was replaced by SchemaAssembler (S2.3).
library;

export 'schema_assembler.dart';

import 'schema_assembler.dart';

/// Backward-compatible name; use [SchemaAssembler].
class SchemaEmitter extends SchemaAssembler {}
