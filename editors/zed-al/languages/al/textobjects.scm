(function_declaration
  body: (block
    "{"
    (_)* @function.inside
    "}")) @function.around

(struct_declaration
  body: (block
    "{"
    (_)* @class.inside
    "}")) @class.around

(enum_declaration
  body: (block
    "{"
    (_)* @class.inside
    "}")) @class.around

(protocol_declaration
  body: (block
    "{"
    (_)* @class.inside
    "}")) @class.around

(line_comment)+ @comment.around
(doc_comment)+ @comment.around
(block_comment) @comment.around
