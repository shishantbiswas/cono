module cono::enums;

// https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Status
enum StatusCode : (int code, String message) {
  CONTINUE {100, "Continue"},
  OK {200, "OK"},
  CREATED {201, "Created"},
  ACCEPTED {202, "Accepted"},
  NO_CONTENT {204, "No Content"},
  MOVED_PERMANENTLY {301, "Moved Permanently"},
  FOUND {302, "Found"},
  SEE_OTHER {303, "See Other"},
  NOT_MODIFIED {304, "Not Modified"},
  TEMPORARY_REDIRECT {307, "Temporary Redirect"},
  PERMANENT_REDIRECT {308, "Permanent Redirect"},
  BAD_REQUEST {400, "Bad Request"},
  UNAUTHORIZED {401, "Unauthorized"},
    FORBIDDEN {403, "Forbidden"},
  NOT_FOUND {404, "Not Found"},
  METHOD_NOT_ALLOWED {405, "Method Not Allowed"},
  REQUEST_TIMEOUT {408, "Request Timeout"},
  CONFLICT {409, "Conflict"},
  CONTENT_TOO_LARGE {413, "Content Too Large"},
  URI_TOO_LONG {414, "URI Too Long"},
  UNSUPPORTED_MEDIA_TYPE {415, "Unsupported Media Type"},
  TOO_MANY_REQUESTS {429, "Too Many Requests"},
  INTERNAL_SERVER_ERROR {500, "Internal Server Error"},
  NOT_IMPLEMENTED {501, "Not Implemented"},
  BAD_GATEWAY {502, "Bad Gateway"},
  SERVICE_UNAVAILABLE {503, "Service Unavailable"},
  GATEWAY_TIMEOUT {504, "Gateway Timeout"},
  HTTP_VERSION_NOT_SUPPORTED {505, "HTTP Version Not Supported"}
}

enum StatusText :(int code, String value){
  OK        {200, "OK"},
  CREATED   {201, "Created"},
  NO_CONTENT {204, "NO_CONTENT"},
  NOT_FOUND {404, "NOT_FOUND"},
  INTERNAL_SERVER_ERROR {500, "INTERNAL_SERVER_ERROR"},
}

// https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/MIME_types/Common_types
enum ContentType : (String ext, String mime_type){
  JSON  {".json","application/json"},
  HTML  {".html","text/html"},
  TXT   {".txt","text/plain"},
  CSS   {".css","text/css"},
  JS    {".js","application/javascript"},
  PNG   {".png","image/png"},
  JPEG  {".jpeg","image/jpeg"},
  GIF   {".gif","image/gif"},
  SVG   {".svg","image/svg+xml"},
  XML   {".xml","application/xml"},
  PDF   {".pdf","application/pdf"},
  MP4   {".mp4","video/mp4"},
  MP3   {".mp3","audio/mpeg"},
  WAV   {".wav","audio/wav"},
  ZIP   {".zip","application/zip"},
  BINARY {".bin","application/octet-stream"}
}

// HTTP Methods
enum HttpVerb : (int val, String str_val) {
  GET     {1, "GET"},
  POST    {2, "POST"},
  PUT     {3, "PUT"},
  PATCH   {4, "PATCH"},
  DELETE  {5, "DELETE" },
  OPTIONS {6, "OPTIONS"},
  CONNECT {7, "CONNECT"},
  HEAD    {8, "HEAD"},
  TRACE   {9, "TRACE"},
}

// WebSocket opcodes (RFC 6455 §11.8)
enum WsOpcode : u8 {
  CONTINUATION  {0},
  TEXT          {1},
  BINARY        {2},
  CONNECTION_CLOSE {8},
  PING          {9},
  PONG          {10},
}
