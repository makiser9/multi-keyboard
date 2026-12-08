cmake_minimum_required(VERSION 3.16)
project(purekey_engine VERSION 1.0.0 LANGUAGES CXX C)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

add_library(purekey_engine STATIC
    src/mmap_dict.cpp
    src/spelling_algebra.cpp
    src/user_learning.cpp
    src/viterbi_decoder.cpp
    src/purekey_c_api.cpp
)

target_include_directories(purekey_engine
    PUBLIC
        ${CMAKE_CURRENT_SOURCE_DIR}/include
    PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/src
)

target_compile_options(purekey_engine PRIVATE -Wall -Wextra -O3)

add_executable(test_engine tests/test_engine.cpp)
target_link_libraries(test_engine PRIVATE purekey_engine)
target_include_directories(test_engine PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
# 测试依赖 assert() 执行打开词库等带副作用的调用：Release 构建也必须保留断言
target_compile_options(test_engine PRIVATE -Wall -Wextra -O3 -UNDEBUG)

add_executable(bench_engine tests/bench_engine.cpp)
target_link_libraries(bench_engine PRIVATE purekey_engine)
target_include_directories(bench_engine PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_compile_options(bench_engine PRIVATE -Wall -Wextra -O3 -UNDEBUG)

# 真实语句准确率评测（用法见 tools/lm_builder/README.md）
add_executable(eval_accuracy tests/eval_accuracy.cpp)
target_link_libraries(eval_accuracy PRIVATE purekey_engine)
target_compile_options(eval_accuracy PRIVATE -Wall -Wextra -O3)
