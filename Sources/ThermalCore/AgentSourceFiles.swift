import Darwin
import Foundation

/// Inspect metadata once per entry. Never change the process working directory
/// or descend through symbolic links. The visitor can stop at its file budget.
enum AgentSourceFiles {
    @discardableResult
    static func visit(_ root:URL,skipHidden:Bool=false,_ visitFile:(String,stat)->Bool)->Int {
        var path=root.path.utf8CString
        return path.withUnsafeMutableBufferPointer { buffer in
            let paths=[buffer.baseAddress,nil]
            guard let tree=fts_open(paths,FTS_PHYSICAL | FTS_NOCHDIR,nil) else{return 1}
            defer {fts_close(tree)}
            var issues=0
            while true {
                errno=0
                guard let entry=fts_read(tree) else{return issues+(errno==0 ? 0:1)}
                let info=Int32(entry.pointee.fts_info)
                if info==FTS_ERR || info==FTS_DNR || info==FTS_NS {
                    // Most registered clients are absent on any given Mac.
                    if entry.pointee.fts_level != 0 || entry.pointee.fts_errno != ENOENT {issues+=1}
                    continue
                }
                guard info==FTS_F || info==FTS_D,let metadata=entry.pointee.fts_statp else{continue}
                let rawPath=entry.pointee.fts_path!
                if skipHidden,entry.pointee.fts_level>0 {
                    let offset=Int(entry.pointee.fts_pathlen)-Int(entry.pointee.fts_namelen)
                    if rawPath[offset]==46 || metadata.pointee.st_flags & UInt32(UF_HIDDEN) != 0 {
                        if info==FTS_D {fts_set(tree,entry,FTS_SKIP)}
                        continue
                    }
                }
                if info==FTS_F,!visitFile(String(cString:rawPath),metadata.pointee) {return issues}
            }
        }
    }
}
