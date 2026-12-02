#include <iostream>
#include <string>

void PrintMessage(const std::string& message)
{
    std::cout << message << std::endl;
}

int main()
{
    std::cin.get();
    int number = 42;

    PrintMessage("Тестируем вывод кириллицы");

    std::cout << "Число: " << number << std::endl;
    std::cout << "Нажмите Enter для выхода..." << std::endl;

    std::cin.get();

    return 0;
}